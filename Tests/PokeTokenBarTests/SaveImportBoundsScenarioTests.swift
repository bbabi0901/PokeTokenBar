import XCTest
@testable import PokeTokenBar

// Scenario tests for the save-import trust boundary around the counters added by #61 (rework round 1).
// An imported or restored save comes from outside the app, so every counter that later feeds arithmetic must be
// normalized at the boundary (`SaveTransfer.sanitized`), or the next `+= 1` traps and the app crashes on every launch.
//
// Interface assumed: none new. `releasedMonCount` must be clamped to 0...SaveTransfer.maxTokenValue by
// `SaveTransfer.sanitized` (same bound as `prayers.count`), which is what `SaveTransfer.decode`,
// `SaveSnapshotManager.loadEnvelope`, and `CompanionStore.load` all route through.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [1: ["en": "P1"]])
private let maxValue = SaveTransfer.maxTokenValue

private func monJSON(_ id: String) -> String {
    #"{"baseID":1,"pathIDs":[1,2],"plannedPathIDs":[1,2,3],"stageIndex":1,"usedAtStage":1200000,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"abilitySlot":1,"level":20,"experienceTokens":1200000,"evolutionCheckedLevel":20,"moves":[]}}"#
}

/// A save that fills every optional field, so the encoded JSON carries every key that can hold a number.
private let richStateJSON = #"""
{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","usedSinceInstall":5000,"spentTokens":1000,"refundedTokens":300,
 "claimedTodayTokensByProvider":{"test":10},"releasedMonCount":3,
 "party":[{"id":"p0","mon":{"baseID":1,"pathIDs":[1,2],"plannedPathIDs":[1,2,3],"stageIndex":1,"usedAtStage":1200000,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","form":"a",
   "profile":{"instanceID":"p0","seed":42,"gender":"male","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilitySlot":1,"abilityName":"overgrow","abilityIsHidden":false,"level":20,"experienceTokens":1200000,"evolutionCheckedLevel":20,"moves":[{"name":"tackle","learnedAtLevel":1}]}}},
  {"id":"e0","egg":{"usage":7,"tier":"rare","pendingHatchID":25,"pendingForm":"a","prayers":{"count":2}}}],
 "boxes":[{"mons":[\#(monJSON("b0"))],"eggs":[{"id":"e1","egg":{"usage":9,"pendingHatchID":4,"prayers":{"count":1}}}]}],
 "representativeID":"p0",
 "dex":[{"id":"d0","baseID":1,"finalID":3,"chainOrder":[1,2,3],"rarity":"common","caughtAt":0,"isShiny":false,"nature":"modest","form":"a",
   "profile":{"instanceID":"d0","seed":7,"gender":"female","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilitySlot":2,"abilityName":"chlorophyll","abilityIsHidden":true,"level":50,"experienceTokens":9000,"evolutionCheckedLevel":50,"moves":[{"name":"vine-whip","learnedAtLevel":3}]},
   "prayers":{"count":4},"names":{"1":{"en":"A"}},"namesVersion":1,"releasedAt":0}],
 "collectedFinals":["1-3"],"inventory":{"shinyCharm":1},"candyGrantTier":{"k":1},"candyWindowEpoch":{"k":"e"},"candyFeatureSeeded":true,
 "notifiedDexCompletions":["gen1"],"dexCompletionsSeeded":true}
"""#

@MainActor
final class SaveImportBoundsScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("save-bounds-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeStore(file: URL) throws -> CompanionStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "save-bounds-\(UUID().uuidString)"))
        return CompanionStore(provider: StubProvider(value: line), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    /// Rich save with the given top-level keys replaced (raw JSON values).
    private func richJSON(overriding: [String: String]) throws -> String {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(richStateJSON.utf8)) as? [String: Any])
        for (key, raw) in overriding {
            object[key] = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: .fragmentsAllowed)
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func envelopeData(_ stateJSON: String) throws -> Data {
        let state = try JSONDecoder().decode(CompanionState.self, from: Data(stateJSON.utf8))
        return try SaveTransfer.encode(state: state, appVersion: "t", deviceName: "t", now: epoch)
    }


    // MARK: Scenario 1: release counter and wallet fields from an imported save

    func test_Given_ImportedSaveWithMaxReleasedCount_When_ReleasingAMon_ThenNoCrashAndCountStaysInBounds() throws {
        let json = try richJSON(overriding: ["releasedMonCount": "\(Int.max)"])
        let envelope = try SaveTransfer.decode(try envelopeData(json))
        XCTAssertLessThanOrEqual(envelope.state.releasedMonCount, maxValue, "the import boundary clamps the counter")

        let store = try makeStore(file: try tempDir().appendingPathComponent("companion-state.json"))
        try store.applySave(envelope, todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        // Guard so a missing clamp shows up as an assertion instead of an overflow trap that kills the test run.
        guard store.state.releasedMonCount < Int.max else { return XCTFail("counter left at Int.max after import") }
        XCTAssertTrue(store.release(slotID: "b0"))
        XCTAssertLessThanOrEqual(store.state.releasedMonCount, maxValue + 1)
        XCTAssertGreaterThan(store.state.releasedMonCount, 0)
    }

    func test_Given_SnapshotRestoreOfSaveWithMaxReleasedCount_When_Loading_ThenTheCounterIsClamped() throws {
        let file = try tempDir().appendingPathComponent("snapshot.json")
        try Data(try richJSON(overriding: ["releasedMonCount": "\(Int.max)"]).utf8).write(to: file)   // bare state, no envelope
        let envelope = try SaveSnapshotManager.loadEnvelope(from: file)
        XCTAssertLessThanOrEqual(envelope.state.releasedMonCount, maxValue)
        XCTAssertGreaterThanOrEqual(envelope.state.releasedMonCount, 0)
    }

    func test_Given_SaveOnDiskWithMaxReleasedCount_When_OpeningAndReleasing_ThenNoCrashAndCountStaysInBounds() throws {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(try richJSON(overriding: ["releasedMonCount": "\(Int.max)"]).utf8).write(to: file)
        let store = try makeStore(file: file)
        guard store.state.releasedMonCount < Int.max else { return XCTFail("counter left at Int.max after load") }
        XCTAssertTrue(store.release(slotID: "b0"))
        XCTAssertLessThanOrEqual(store.state.releasedMonCount, maxValue + 1)
    }

    func test_Given_ImportedSaveWithNegativeReleasedCount_When_Releasing_ThenCountsFromZero() throws {
        let envelope = try SaveTransfer.decode(try envelopeData(try richJSON(overriding: ["releasedMonCount": "-7"])))
        XCTAssertEqual(envelope.state.releasedMonCount, 0)
        let store = try makeStore(file: try tempDir().appendingPathComponent("companion-state.json"))
        try store.applySave(envelope, todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertTrue(store.release(slotID: "b0"))
        XCTAssertEqual(store.state.releasedMonCount, 1)
    }

    func test_Given_ImportedSaveWithHugeOrNegativeRefundedTokens_When_ReadingTheBalance_ThenNoCrashAndItIsInBounds() throws {
        for (raw, label) in [("\(Int.max)", "max"), ("-9", "negative"), ("\(Int.min)", "min")] {
            let json = try richJSON(overriding: ["refundedTokens": raw, "usedSinceInstall": "\(Int.max)", "spentTokens": "0"])
            let envelope = try SaveTransfer.decode(try envelopeData(json))
            let store = try makeStore(file: try tempDir().appendingPathComponent("companion-state.json"))
            try store.applySave(envelope, todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
            let balance = store.availableTokens
            XCTAssertGreaterThanOrEqual(balance, 0, label)
            XCTAssertLessThanOrEqual(balance, 2 * maxValue, label)
        }
    }

    // MARK: Scenario 2: mechanical guard over every numeric field

    /// Allow-list of numeric paths (array indices written as `[]`) that may legitimately hold any value, because
    /// no arithmetic ever touches them. Everything else must come out of the import boundary in 0...maxTokenValue.
    /// A new numeric field that is not sanitized fails this test by name.
    private static let allowedUnbounded: [String: String] = [
        "state.party[].mon.baseID": "species id, only used as a lookup key",
        "state.party[].mon.pathIDs[]": "species ids, lookup keys (duplicates are removed by sanitized)",
        "state.party[].mon.plannedPathIDs[]": "species ids, lookup keys",
        "state.boxes[].mons[].baseID": "species id, lookup key",
        "state.boxes[].mons[].pathIDs[]": "species ids, lookup keys",
        "state.boxes[].mons[].plannedPathIDs[]": "species ids, lookup keys",
        "state.party[].egg.pendingHatchID": "species id, lookup key",
        "state.boxes[].eggs[].egg.pendingHatchID": "species id, lookup key",
        "state.dex[].baseID": "species id, lookup key",
        "state.dex[].finalID": "species id, lookup key",
        "state.dex[].chainOrder[]": "species ids, lookup keys",
        "state.party[].mon.profile.seed": "UInt64 RNG seed, consumed only with wrapping operators (&+=, &*)",
        "state.boxes[].mons[].profile.seed": "UInt64 RNG seed, wrapping operators only",
        "state.dex[].profile.seed": "UInt64 RNG seed, wrapping operators only",
        "state.party[].mon.profile.abilitySlot": "PokeAPI slot number, compared for equality only",
        "state.boxes[].mons[].profile.abilitySlot": "PokeAPI slot number, equality only",
        "state.dex[].profile.abilitySlot": "PokeAPI slot number, equality only",
        "state.candyGrantTier.k": "limit-window tier: only set to 1, compared, and merged with max()",
        "state.dex[].prayers.count": "display-only record on a graduated individual; nothing increments it (only egg prayers are incremented, and those are clamped)",
        "state.inventory.shinyCharm": "item count: buy() needs count == 0 before it adds 1, so a huge or negative value never reaches the +=",
        "state.dex[].namesVersion": "compared with currentNamesVersion for equality only",
    ]

    private enum Step { case key(String), index(Int) }

    private func collectLeaves(_ node: Any, _ path: [Step] = [], into out: inout [(path: [Step], isDouble: Bool)]) {
        if let dict = node as? [String: Any] {
            for (k, v) in dict { collectLeaves(v, path + [.key(k)], into: &out) }
        } else if let arr = node as? [Any] {
            for (i, v) in arr.enumerated() { collectLeaves(v, path + [.index(i)], into: &out) }
        } else if let n = node as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            out.append((path, CFNumberIsFloatType(n)))
        }
    }

    private func name(_ path: [Step]) -> String {
        path.map { step -> String in
            switch step { case .key(let k): return "." + k; case .index: return "[]" }
        }.joined().dropFirst().description
    }

    private func setValue(_ node: Any, _ path: ArraySlice<Step>, _ value: Any) -> Any {
        guard let step = path.first else { return value }
        switch step {
        case .key(let k):
            var d = node as! [String: Any]
            d[k] = setValue(d[k]!, path.dropFirst(), value)
            return d
        case .index(let i):
            var a = node as! [Any]
            a[i] = setValue(a[i], path.dropFirst(), value)
            return a
        }
    }

    private func value(at path: [Step], in root: Any) -> Any? {
        var cur: Any? = root
        for step in path {
            switch step {
            case .key(let k): cur = (cur as? [String: Any])?[k]
            case .index(let i): cur = (cur as? [Any]).flatMap { $0.indices.contains(i) ? $0[i] : nil }
            }
        }
        return cur
    }

    func test_Given_EveryNumericFieldOfTheSaveSetToExtremes_When_ImportingIt_ThenEachComesOutWithinBoundsOrIsAllowListed() throws {
        let base = try envelopeData(richStateJSON)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: base) as? [String: Any])
        var leaves: [(path: [Step], isDouble: Bool)] = []
        collectLeaves(try XCTUnwrap(root["state"]), [.key("state")], into: &leaves)

        // The fixture must reach the fields this guard exists for; if the model drops them the guard is blind.
        let names = Set(leaves.map { name($0.path) })
        for expected in ["state.releasedMonCount", "state.refundedTokens", "state.spentTokens", "state.usedSinceInstall",
                         "state.party[].egg.prayers.count", "state.party[].mon.profile.level", "state.dex[].profile.experienceTokens"] {
            XCTAssertTrue(names.contains(expected), "fixture lacks \(expected)")
        }
        // Every allow-list entry must still match a real field, so stale entries do not hide a renamed one.
        for key in Self.allowedUnbounded.keys { XCTAssertTrue(names.contains(key), "stale allow-list entry \(key)") }

        var violations: [String] = []
        for leaf in leaves where Self.allowedUnbounded[name(leaf.path)] == nil {
            let extremes: [Any] = leaf.isDouble ? [1e300, -1e300] : [Int.max, -5, Int.min]
            for extreme in extremes {
                var mutated = root
                mutated = setValue(mutated, leaf.path[...], extreme) as! [String: Any]
                let data = try JSONSerialization.data(withJSONObject: mutated)
                guard let decoded = try? SaveTransfer.decode(data) else { continue }   // rejected outright is safe
                let again = try JSONSerialization.jsonObject(
                    with: try SaveTransfer.encode(state: decoded.state, appVersion: "t", deviceName: "t", now: epoch))
                guard let out = value(at: leaf.path, in: again) as? NSNumber else { continue }   // dropped by lenient decode is safe
                let v = out.doubleValue
                if !(v.isFinite && v >= 0 && v <= Double(maxValue)) {
                    violations.append("\(name(leaf.path)) = \(extreme) -> \(out)")
                }
            }
        }
        XCTAssertTrue(violations.isEmpty, "numeric fields that leave the import boundary out of 0...\(maxValue):\n"
                      + Set(violations).sorted().joined(separator: "\n"))
    }
}
