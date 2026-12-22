import Foundation

private struct TradeIntro: Codable { var id: String; var n: String; var v: Int }
private let acceptFrame = Data("accept".utf8), declineFrame = Data("decline".utf8)

/// The first frames on a new link (#98): the requester introduces itself, the other side's user answers.
/// Nothing reaches the session before an accept, and a decline reaches the requester as `.declined`.
enum TradeHandshake {
    /// Requester side: send who we are, wait for the verdict. Messages that follow the accept stay buffered in the channel.
    /// A dead link, or a reply that is neither accept nor decline, is `.connectionFailed`.
    @MainActor
    static func request(channel: TradeFramedChannel, me: TradePeer) async throws -> any TradeChannel {
        let verdict = TradeGate()
        channel.onReceive = { data in
            channel.onReceive = nil
            channel.onDisconnect = nil
            if data == acceptFrame { verdict.open() } else { channel.close(); verdict.fail(data == declineFrame ? TradeNearbyError.declined : TradeNearbyError.connectionFailed) }
        }
        channel.onDisconnect = { verdict.fail() }
        if let intro = try? JSONEncoder().encode(TradeIntro(id: me.deviceID, n: me.displayName, v: TradeSession.protocolVersion)) { channel.send(intro) }
        do {
            try await withTaskCancellationHandler { try await verdict.wait() } onCancel: { Task { @MainActor in verdict.fail(CancellationError()) } }
        } catch {
            channel.onReceive = nil
            channel.onDisconnect = nil
            channel.close()
            throw error
        }
        return channel
    }
}

/// Listener side (one per transport): reads the intro on each new link, then hands the user a request. The link carries on only after `accept()`.
/// Before the answer a link may send nothing more; silence past `introTimeout` closes it; only one request is pending at a time.
@MainActor
final class TradeHandshakeListener {
    private enum Phase { case awaitingIntro, pending, done }
    private final class Link { var phase = Phase.awaitingIntro; var holdsSlot = false; let alive = TradeGate(); var timer: Task<Void, Never>? }

    private let introTimeout: Duration
    private let deliver: (TradeIncomingRequest) -> Void
    private var slotTaken = false

    init(introTimeout: Duration = .seconds(10), deliver: @escaping (TradeIncomingRequest) -> Void) {
        self.introTimeout = introTimeout
        self.deliver = deliver
    }

    func listen(on stream: any TradeByteStream) {
        let channel = TradeFramedChannel(stream: stream)
        let link = Link()
        // The channel is held by its own handler until the link is answered, closed, or dropped.
        channel.onReceive = { [weak self] data in self?.received(data, link, channel) }
        channel.onDisconnect = { [weak self, weak channel] in
            channel?.onReceive = nil
            self?.end(link)
        }
        link.timer = Task { [weak self, weak channel] in
            try? await Task.sleep(for: self?.introTimeout ?? .zero)
            guard !Task.isCancelled, link.phase == .awaitingIntro, let channel else { return }
            self?.kill(link, channel)
        }
    }

    private func received(_ data: Data, _ link: Link, _ channel: TradeFramedChannel) {
        switch link.phase {
        case .awaitingIntro:
            link.timer?.cancel()
            guard let intro = try? JSONDecoder().decode(TradeIntro.self, from: data), (1...128).contains(intro.id.utf8.count), intro.n.utf8.count <= 256 else {
                return kill(link, channel)
            }
            guard !slotTaken else {
                link.phase = .done
                channel.onReceive = nil
                channel.onDisconnect = nil
                channel.send(declineFrame)
                return channel.close()
            }
            slotTaken = true
            link.holdsSlot = true
            link.phase = .pending
            deliver(TradeIncomingRequest(
                peer: TradePeer(deviceID: intro.id, displayName: intro.n),
                accept: { [weak self] in
                    if link.alive.hasFailed || link.phase != .pending { throw TradeNearbyError.connectionFailed }
                    link.phase = .done
                    self?.release(link)
                    channel.onReceive = nil
                    channel.onDisconnect = nil
                    channel.send(acceptFrame)
                    return channel
                },
                decline: { [weak self] in
                    guard link.phase == .pending else { return }
                    link.phase = .done
                    self?.release(link)
                    channel.onReceive = nil
                    channel.onDisconnect = nil
                    channel.send(declineFrame)
                    channel.close()
                }))
        case .pending:
            kill(link, channel)   // anything before the answer is a protocol violation
        case .done:
            break
        }
    }

    /// Close the link and kill its request (if any).
    private func kill(_ link: Link, _ channel: TradeFramedChannel) {
        link.timer?.cancel()
        channel.onReceive = nil
        channel.onDisconnect = nil
        end(link)
        channel.close()
    }

    private func end(_ link: Link) {
        link.timer?.cancel()
        link.alive.fail()
        if link.phase != .done { link.phase = .done }
        release(link)
    }

    private func release(_ link: Link) {
        guard link.holdsSlot else { return }
        link.holdsSlot = false
        slotTaken = false
    }
}
