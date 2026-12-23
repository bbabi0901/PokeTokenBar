import Network
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #109 (keep the popover open through the local network prompt, and show when access is off; epic #93; D50, D53, D55).
// A fake transport stands in for the network; saves are temp files; nothing touches the real save, UserDefaults.standard or the network.
//
// Interface these tests assume (new; see report).
//   UI/PopoverView.swift  PopoverNavigation.keepsPopoverOpenOnFocusLoss: Bool { get }   // true exactly while tradeScreen != nil
//   Core/TradeNearby.swift
//     protocol TradeTransport gains   var onLocalNetworkDenied: ((Bool) -> Void)? { get set }
//       // true = the transport was told local network access is denied (waiting with PolicyDenied), false = ready again. Transports that
//       // cannot tell (Multipeer) need not implement it: a protocol-extension default (get { nil }, set {}) keeps them compiling.
//     TradeNearby gains   var onLocalNetworkDenied: ((Bool) -> Void)?      // forwards the transports' reports
//   Core/TradeScreenModel.swift
//     TradeScreenModel.localNetworkDenied: Bool { get }                    // false at open(); set by the reports while open; false again after close()
//     static let localNetworkSettingsURL: URL                              // x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork
//   Core/TradeNetworkTransport.swift
//     TradeNetworkTransport.isPolicyDenied(_ error: NWError) -> Bool       // pure: true only for .dns(PolicyDenied = -65570)
//   Core/Localization.swift
//     L.localNetworkDeniedNotice: String      // ko: 로컬 네트워크 접근이 꺼져 있어 근처 Mac을 찾을 수 없습니다
//     L.localNetworkOpenSettings: String      // ko: 설정 열기   (no existing "open settings" string: `L.settings` is the noun only)

private struct EmptyProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor private final class FakeTransport: TradeTransport {
    let kind: TradeTransportKind
    var onPeersChanged: (([TradePeer]) -> Void)?
    var onIncoming: ((TradeIncomingRequest) -> Void)?
    var onLocalNetworkDenied: ((Bool) -> Void)?
    private(set) var starts = 0, stops = 0, running = false
    var failure: TradeNearbyError?
    init(_ kind: TradeTransportKind = .network) { self.kind = kind }
    func start() { starts += 1; running = true }
    func stop() { stops += 1; running = false }
    func show(_ peers: [TradePeer]) { onPeersChanged?(peers) }
    /// What the real transport does when the OS says access is off / on again.
    func report(denied: Bool) { onLocalNetworkDenied?(denied) }
    func connect(to peer: TradePeer) async throws -> any TradeChannel { throw failure ?? TradeNearbyError.connectionFailed }
}

@MainActor
final class TradePermissionScenarioTests: XCTestCase {
    private func makeModel(journal: Bool = false) throws -> (TradeScreenModel, FakeTransport, CompanionStore) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trade-permission-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        var state = CompanionState()
        state.boxes = [Box()]
        try JSONEncoder().encode(state).write(to: file)
        let suite = "trade-permission-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: EmptyProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        if journal {
            store.beginPendingTrade(PendingTrade(tradeID: "t-C", partnerDeviceID: "device-C", givenID: "x", receivedID: "y", receivedSlot: Data(), givenSpeciesID: nil))
        }
        let transport = FakeTransport()
        let nearby = TradeNearby(deviceID: "device-A", displayName: "Red", transports: [transport], connectTimeout: .milliseconds(200))
        return (TradeScreenModel(store: store, nearby: nearby), transport, store)
    }

    // MARK: AC1 — the popover stays while the trade screen is open

    func test_Given_ABoxTabThatNeverOpenedTheTradeScreen_When_ItIsChecked_Then_TheHoldIsOff() {
        let nav = PopoverNavigation()
        XCTAssertFalse(nav.keepsPopoverOpenOnFocusLoss)
        nav.tab = .box
        XCTAssertFalse(nav.keepsPopoverOpenOnFocusLoss)
    }

    func test_Given_TheTradeScreenIsOpened_When_ItIsClosedByBackTabSettingsRecapPopoverCloseOrReset_Then_TheHoldIsOnWhileOpenAndOffAfterEachWay() throws {
        for way in ["back", "tab", "settings", "recap", "popoverDidClose", "reset"] {
            let (model, _, _) = try makeModel()
            let nav = PopoverNavigation()
            nav.tab = .box
            nav.openTrade(model)
            XCTAssertTrue(nav.keepsPopoverOpenOnFocusLoss, "\(way): on while open")
            switch way {
            case "back": nav.closeTrade()
            case "tab": nav.tab = .shop
            case "settings": nav.showSettings = true
            case "recap": nav.showingRecap = true
            case "popoverDidClose": nav.popoverDidClose()
            default: nav.reset()
            }
            XCTAssertFalse(nav.keepsPopoverOpenOnFocusLoss, "\(way): off after")
            XCTAssertNil(nav.tradeScreen, way)
        }
    }

    func test_Given_TheTradeScreenIsReplacedByAnother_When_TheFirstIsStopped_Then_TheHoldStaysOnForTheNewOne() throws {
        let (first, _, _) = try makeModel(), (second, _, _) = try makeModel()
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.openTrade(first)
        nav.openTrade(second)
        XCTAssertTrue(nav.keepsPopoverOpenOnFocusLoss)
        nav.closeTrade()
        XCTAssertFalse(nav.keepsPopoverOpenOnFocusLoss)
    }

    // MARK: AC2 — the permission signal

    func test_Given_AnOpenLobby_When_TheTransportReportsDeniedAndThenReady_Then_TheNoticeTurnsOnAndOff() throws {
        let (model, transport, _) = try makeModel()
        XCTAssertFalse(model.localNetworkDenied)
        model.open()
        XCTAssertFalse(model.localNetworkDenied, "starts false")
        transport.report(denied: true)
        XCTAssertTrue(model.localNetworkDenied)
        transport.report(denied: true)
        XCTAssertTrue(model.localNetworkDenied, "a repeat changes nothing")
        transport.report(denied: false)
        XCTAssertFalse(model.localNetworkDenied)
    }

    func test_Given_TheNoticeIsOn_When_TheScreenIsClosedAndOpenedAgain_Then_ItStartsOffAndTheNextDenialTurnsItOnAgain() throws {
        let (model, transport, _) = try makeModel()
        model.open()
        transport.report(denied: true)
        XCTAssertTrue(model.localNetworkDenied)
        model.close()
        XCTAssertFalse(model.localNetworkDenied, "closing resets it")
        model.open()
        XCTAssertFalse(model.localNetworkDenied, "a reopened screen starts off")
        transport.report(denied: true)
        XCTAssertTrue(model.localNetworkDenied)
    }

    // MARK: AC3 — texts and the settings address

    func test_Given_TheSettingsAddress_When_ItIsRead_Then_ItIsTheLocalNetworkPrivacyPane() {
        XCTAssertEqual(TradeScreenModel.localNetworkSettingsURL.absoluteString, "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")
    }

    func test_Given_EveryLanguage_When_TheNoticeAndButtonTextsAreBuilt_Then_BothExistAreDifferentFromEachOtherAndTheNoticesDifferAcrossLanguages() {
        var notices = Set<String>()
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertFalse(l.localNetworkDeniedNotice.isEmpty, "\(lang)")
            XCTAssertFalse(l.localNetworkOpenSettings.isEmpty, "\(lang)")
            XCTAssertNotEqual(l.localNetworkDeniedNotice, l.localNetworkOpenSettings, "\(lang)")
            notices.insert(l.localNetworkDeniedNotice)
        }
        XCTAssertEqual(notices.count, AppLanguage.allCases.count)
    }

    func test_Given_Korean_When_TheNoticeAndButtonTextsAreBuilt_Then_TheyAreTheExactSentences() {
        XCTAssertEqual(L(.ko).localNetworkDeniedNotice, "로컬 네트워크 접근이 꺼져 있어 근처 Mac을 찾을 수 없습니다")
        XCTAssertEqual(L(.ko).localNetworkOpenSettings, "설정 열기")
    }

    // MARK: Pure: which error means "denied"

    func test_Given_ADNSPolicyDeniedErrorAndOtherErrors_When_ClassifiedByTheTransport_Then_OnlyPolicyDeniedIsADenial() {
        XCTAssertTrue(TradeNetworkTransport.isPolicyDenied(.dns(-65570)), "kDNSServiceErr_PolicyDenied")
        XCTAssertFalse(TradeNetworkTransport.isPolicyDenied(.dns(-65537)), "another DNS error (Unknown)")
        XCTAssertFalse(TradeNetworkTransport.isPolicyDenied(.dns(-65563)), "another DNS error (ServiceNotRunning)")
        XCTAssertFalse(TradeNetworkTransport.isPolicyDenied(.posix(.ECONNREFUSED)), "a POSIX error")
        XCTAssertFalse(TradeNetworkTransport.isPolicyDenied(.posix(.EPERM)), "a POSIX error that sounds like a permission")
    }

    // MARK: AC4 — failure paths

    func test_Given_AnOpenLobbyWhoseConnectFailsForAnotherReason_When_APeerIsRequested_Then_NoPermissionNoticeShows() async throws {
        let (model, transport, _) = try makeModel()
        let peer = TradePeer(deviceID: "device-B", displayName: "Blue")
        model.open()
        transport.show([peer])
        transport.failure = .connectionFailed
        model.request(peer)
        for _ in 0..<100 where model.notice == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.notice, .connectionFailed)
        XCTAssertFalse(model.localNetworkDenied, "a failed connect is not a denial")
        transport.report(denied: false)
        XCTAssertFalse(model.localNetworkDenied, "a ready report alone does not turn it on")
    }

    func test_Given_TheScreenWasClosed_When_ALateDenialArrives_Then_NothingChangesNotEvenAfterOpeningAgain() throws {
        let (model, transport, _) = try makeModel()
        model.open()
        model.close()
        transport.report(denied: true)
        XCTAssertFalse(model.localNetworkDenied)
        model.open()
        XCTAssertFalse(model.localNetworkDenied, "the late report was not remembered")
    }

    func test_Given_TheNoticeIsOn_When_BackIsPressed_Then_TheBoxShowsAndTheNoticeIsGone() throws {
        let (model, transport, _) = try makeModel()
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.openTrade(model)
        transport.report(denied: true)
        XCTAssertTrue(model.localNetworkDenied)
        nav.closeTrade()
        XCTAssertNil(nav.tradeScreen)
        XCTAssertEqual(nav.tab, .box)
        XCTAssertFalse(model.localNetworkDenied)
        XCTAssertFalse(transport.running)
    }

    func test_Given_TheNoticeIsOnAndARecordIsOpen_When_ClearIsAskedAndConfirmed_Then_TheRecordIsClearedAndTheLobbyKeepsWorking() throws {
        let (model, transport, store) = try makeModel(journal: true)
        model.open()
        transport.report(denied: true)
        XCTAssertTrue(model.hasPendingTrade)
        model.askClearPendingTrade()
        XCTAssertTrue(model.isConfirmingClear)
        model.clearPendingTrade()
        XCTAssertNil(store.state.pendingTrade)
        XCTAssertFalse(model.hasPendingTrade)
        XCTAssertEqual(model.phase, .lobby)
        XCTAssertTrue(model.localNetworkDenied, "the notice is about access, not about the record")
        transport.show([TradePeer(deviceID: "device-B", displayName: "Blue")])
        XCTAssertEqual(model.peers.count, 1, "the list still updates")
    }
}
