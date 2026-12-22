import Foundation

/// The first frames on a new link (#98): the requester introduces itself, the other side's user answers.
/// Nothing reaches the session before an accept, and a decline reaches the requester as `.declined`.
enum TradeHandshake {
    private struct Intro: Codable { var id: String; var n: String; var v: Int }
    private static let accept = Data("accept".utf8), decline = Data("decline".utf8)

    /// Requester side: send who we are, wait for the verdict. Messages that follow the accept stay buffered in the channel.
    @MainActor
    static func request(channel: TradeFramedChannel, me: TradePeer) async throws -> any TradeChannel {
        let verdict = TradeGate()
        channel.onReceive = { data in
            channel.onReceive = nil
            channel.onDisconnect = nil
            if data == accept { verdict.open() } else { channel.close(); verdict.fail(data == decline ? TradeNearbyError.declined : TradeNearbyError.connectionFailed) }
        }
        channel.onDisconnect = { verdict.fail() }
        if let intro = try? JSONEncoder().encode(Intro(id: me.deviceID, n: me.displayName, v: TradeSession.protocolVersion)) { channel.send(intro) }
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

    /// Listener side: read the intro, then hand the user a request. The link carries on only after `accept()`.
    @MainActor
    static func listen(on stream: any TradeByteStream, deliver: @escaping (TradeIncomingRequest) -> Void) {
        let channel = TradeFramedChannel(stream: stream)
        // The channel is held by its own handler until the intro arrives or the link drops.
        channel.onReceive = { data in
            channel.onReceive = nil
            guard let intro = try? JSONDecoder().decode(Intro.self, from: data), !intro.id.isEmpty, intro.id.utf8.count <= 128, intro.n.utf8.count <= 256 else {
                channel.onDisconnect = nil
                channel.close()
                return
            }
            let alive = TradeGate()
            channel.onDisconnect = { alive.fail() }
            let request = TradeIncomingRequest(
                peer: TradePeer(deviceID: intro.id, displayName: intro.n),
                accept: {
                    if alive.hasFailed { throw TradeNearbyError.connectionFailed }
                    channel.onDisconnect = nil
                    channel.send(accept)
                    return channel
                },
                decline: {
                    channel.onDisconnect = nil
                    channel.send(decline)
                    channel.close()
                })
            deliver(request)
        }
        channel.onDisconnect = { [weak channel] in channel?.onReceive = nil }
    }
}
