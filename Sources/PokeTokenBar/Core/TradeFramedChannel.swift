import Foundation

/// What a transport gives: a plain byte pipe (#98). Callbacks arrive on the main actor.
@MainActor
protocol TradeByteStream: AnyObject {
    /// The link already ended (peer or local), so a channel made over it reports the end itself instead of waiting for a callback that already happened.
    var isClosed: Bool { get }
    var onBytes: ((Data) -> Void)? { get set }
    /// The peer or the link went away. Not called for a local `close()`.
    var onClosed: (() -> Void)? { get set }
    func write(_ bytes: Data)
    func close()
}

/// A `TradeChannel` over a byte stream: frames outgoing messages, decodes incoming ones, and holds whole messages
/// until `onReceive` is set. A broken frame closes the stream and ends like a dropped link.
@MainActor
final class TradeFramedChannel: TradeChannel {
    var onReceive: ((Data) async -> Void)? { didSet { drain() } }
    var onDisconnect: (() async -> Void)? { didSet { drain() } }

    private let stream: any TradeByteStream
    private var decoder = TradeFrameDecoder()
    private var inbox: [Data] = []
    private var dead = false, closedLocally = false, disconnectPending = false, disconnectFired = false, draining = false

    init(stream: any TradeByteStream) {
        self.stream = stream
        // The stream keeps the channel alive until the link ends (`detach`), so a channel nobody else holds still delivers.
        stream.onBytes = { self.bytes($0) }
        stream.onClosed = { self.linkEnded() }
        if stream.isClosed { linkEnded() }
    }

    func send(_ data: Data) {
        guard !dead, !closedLocally else { return }
        stream.write(TradeFrame.encode(data))
    }

    func close() {
        guard !closedLocally else { return }
        closedLocally = true
        inbox.removeAll()
        detach()
        stream.close()
    }

    private func detach() {
        stream.onBytes = nil
        stream.onClosed = nil
    }

    private func bytes(_ data: Data) {
        guard !dead, !closedLocally else { return }
        do { inbox += try decoder.feed(data); drain() } catch {
            inbox.removeAll()
            stream.close()
            linkEnded()
        }
    }

    private func linkEnded() {
        guard !dead, !closedLocally else { return }
        dead = true
        detach()
        disconnectPending = true
        drain()
    }

    /// One message at a time (the handler may await); the disconnect comes after the messages that arrived before it.
    private func drain() {
        guard !draining else { return }
        draining = true
        Task { await run() }
    }

    private func run() async {
        while !closedLocally {
            if let handler = onReceive, !inbox.isEmpty { await handler(inbox.removeFirst()); continue }
            if disconnectPending, !disconnectFired, inbox.isEmpty || onReceive == nil, let handler = onDisconnect {
                disconnectFired = true
                await handler()
            }
            break
        }
        draining = false
    }
}
