import XCTest
@testable import PokeTokenBar

final class TradeJournalTests: XCTestCase {
    private func journaled() -> CompanionState {
        var s = CompanionState()
        s.pendingTrade = PendingTrade(tradeID: "t", partnerDeviceID: "d", givenID: "g", receivedID: "r", receivedSlot: Data("{}".utf8), givenSpeciesID: 1)
        return s
    }

    func test_Given_AJournal_When_ExportedOrImported_Then_ItIsNotCarried() throws {
        let data = try SaveTransfer.encode(state: journaled(), appVersion: "t", deviceName: "d", now: Date())
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("pendingTrade"))
        var env = try SaveTransfer.decode(data)
        env.state.pendingTrade = journaled().pendingTrade
        let tampered = try { () -> Data in let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return try e.encode(env) }()
        XCTAssertNil(try SaveTransfer.decode(tampered).state.pendingTrade, "a file that carries one anyway is stripped")
    }

    func test_Given_AJournal_When_EncodedAndDecoded_Then_ItRoundTripsAndNilIsOmitted() throws {
        let data = try JSONEncoder().encode(journaled())
        XCTAssertEqual(try JSONDecoder().decode(CompanionState.self, from: data).pendingTrade, journaled().pendingTrade)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(CompanionState()), as: UTF8.self).contains("pendingTrade"))
    }
}
