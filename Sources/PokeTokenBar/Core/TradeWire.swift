import Foundation

/// One trade message (#96). Received bytes are untrusted: the decoder is strict about shape and size, and the session
/// checks which fields each `type` needs. Unknown extra keys are ignored.
struct TradeWire: Codable {
    static let maxBytes = 128 * 1024
    static let types: Set<String> = ["hello", "offer", "confirm", "ready", "reject", "commit", "recover", "recoverAck"]

    var type: String
    var version: Int?
    var deviceID: String?
    /// hello: a random value per session; both sides mix it into the trade id so trading the same two individuals back gets a new id.
    var nonce: String?
    /// offer: the offered `PartySlot` JSON. rev counts the sender's offers; a confirm names the rev it saw on both sides.
    var slot: Data?
    var rev: Int?
    var seen: Int?
    var reason: TradeRejection?
    var tradeID: String?
    var givenID: String?
    var applied: Bool?
}
