import Foundation

/// A one-shot "ready or failed" wait (#98) that resolves once: a result that lands before `wait` is kept.
@MainActor
final class TradeGate {
    private var result: Result<Void, Error>?
    private var continuation: CheckedContinuation<Void, Error>?
    private var timer: Task<Void, Never>?

    var hasFailed: Bool { if case .failure = result { true } else { false } }

    func open() { settle(.success(())) }
    func fail(_ error: Error = TradeNearbyError.connectionFailed) { settle(.failure(error)) }

    func wait(timeout: Duration? = nil) async throws {
        if let result { return try result.get() }
        if let timeout {
            timer = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { self?.fail() }
            }
        }
        try await withCheckedThrowingContinuation { continuation = $0 }
    }

    private func settle(_ r: Result<Void, Error>) {
        guard result == nil else { return }
        result = r
        timer?.cancel()
        continuation?.resume(with: r)
        continuation = nil
    }
}
