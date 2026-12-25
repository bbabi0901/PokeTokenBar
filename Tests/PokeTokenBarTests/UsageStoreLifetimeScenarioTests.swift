import XCTest
@testable import PokeTokenBar

// #108 AC1: a dropped UsageStore is deallocated. Its repeating timers must not keep it alive
// (a leaked store kept refreshing during unrelated tests).
//
// Existing API only (UsageStore.init(providers:...autoRefresh:defaults:), suspendPolling()); nothing new is needed.

private final class NoDailyProvider: UsageProvider, @unchecked Sendable {
    let id = "lifetime_test"
    let displayName = "Lifetime Test"
    let reportsCost = false
    func fetchDaily() async throws -> DailyUsage? { nil }
    func fetchEnrichment() async -> ProviderEnrichment { ProviderEnrichment() }
}

private struct NoClaudeLimits: ClaudeLimitsProviding {
    func fetch(allowKeychainPrompt: Bool) async throws -> LimitStatus { throw LimitsError.keychainInteractionNotAllowed }
}

private struct NoCodexLimits: CodexLimitsProviding {
    func fetch() async throws -> CodexRateLimitStatus? { nil }
}

private struct NoAntigravityLimits: AntigravityLimitsProviding {
    func fetch(allowKeychainPrompt: Bool) async throws -> AntigravityRateLimitStatus { throw LimitsError.keychainInteractionNotAllowed }
}

private struct NoStatusChecks: ProviderStatusProviding {
    func fetch() async -> [String: ProviderStatus] { [:] }
}

private struct NoSessionKeys: SessionKeyManaging {
    func credential() -> SessionKeyCredential? { nil }
    func organizations(sessionKey: String) async throws -> [SessionKeyOrganization] { [] }
    func save(key: String, organizationID: String?) throws {}
    func clear() {}
}

@MainActor
final class UsageStoreLifetimeScenarioTests: XCTestCase {
    private final class WeakStore { weak var store: UsageStore? }

    /// Builds a store the way tests normally do (temp defaults, fake providers, nothing real) and returns only a weak
    /// reference, so no strong reference survives this scope. `configure` runs on the live store before it is dropped.
    private func dropped(autoRefresh: Bool, configure: (UsageStore) -> Void = { _ in }) throws -> WeakStore {
        let suite = "usage-store-lifetime-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(120.0, forKey: "refreshInterval")
        let store = UsageStore(
            providers: [NoDailyProvider()],
            claudeLimitsProvider: NoClaudeLimits(),
            additionalClaudeLimitsProvider: { _ in NoClaudeLimits() },
            discoverClaudeConfigDirs: { [] },
            readDefaultIdentity: { nil },
            readLastPrompt: { _ in nil },
            claudeUsageEntries: { _ in [] },
            codexLimitsProvider: NoCodexLimits(),
            antigravityLimitsProvider: NoAntigravityLimits(),
            statusProvider: NoStatusChecks(),
            sessionKeys: NoSessionKeys(),
            autoRefresh: autoRefresh,
            defaults: defaults,
            displaysAsleep: { false })
        configure(store)
        let weak = WeakStore()
        weak.store = store
        return weak
    }

    /// The run loop gets a moment: pending tasks and timers may legitimately hold the store for a short while.
    private func waitUntilReleased(_ weak: WeakStore) async throws {
        let end = ContinuousClock.now + .seconds(3)
        while weak.store != nil && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(50)) }
    }

    func test_Given_AStoreWithARepeatingRefreshTimer_When_TheLastReferenceIsDropped_Then_ItIsDeallocated() async throws {
        let weak = try dropped(autoRefresh: true) { XCTAssertTrue($0.isPollingTimerScheduled, "the Given: a repeating refresh timer is running") }
        try await waitUntilReleased(weak)
        XCTAssertNil(weak.store, "the polling Timer's closure keeps the store alive")
    }

    func test_Given_AStoreWhosePollingWasSuspended_When_TheLastReferenceIsDropped_Then_ItIsDeallocated() async throws {
        let weak = try dropped(autoRefresh: false) {
            $0.suspendPolling()
            XCTAssertTrue($0.isSuspendedProbeScheduled, "the Given: the suspended-polling probe timer is running")
        }
        try await waitUntilReleased(weak)
        XCTAssertNil(weak.store, "the suspended-polling probe Timer's closure keeps the store alive")
    }
}
