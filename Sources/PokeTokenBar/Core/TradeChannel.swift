import Foundation

/// The message pipe a trade session talks over (#96, D50). The real transport comes later; tests use an in-memory pair.
@MainActor
protocol TradeChannel: AnyObject, Sendable {
    /// One whole message per call. The session finishes all its work (awaits included) before returning.
    var onReceive: ((Data) async -> Void)? { get set }
    /// The peer or the link went away. Not called for a local `close()`.
    var onDisconnect: (() async -> Void)? { get set }
    /// Fire and forget; silently dropped on a dead link.
    func send(_ data: Data)
    /// Local hang-up; the peer gets `onDisconnect`.
    func close()
}
