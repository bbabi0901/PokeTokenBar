import Foundation

/// Length-prefixed message frames over a byte stream (#98): 4-byte big-endian length, then the payload.
enum TradeFrame {
    static func encode(_ message: Data) -> Data {
        let n = UInt32(message.count)
        return Data([UInt8(n >> 24), UInt8((n >> 16) & 255), UInt8((n >> 8) & 255), UInt8(n & 255)]) + message
    }
}

enum TradeFrameError: Error, Equatable { case tooLarge(declared: Int) }

/// Splits incoming bytes back into whole messages. A declared length over `maxBytes` throws before the payload is awaited.
struct TradeFrameDecoder {
    private let maxBytes: Int
    private var buffer = Data()

    init(maxBytes: Int = TradeWire.maxBytes) { self.maxBytes = maxBytes }

    /// Bytes of an unfinished frame (even part of a length prefix) are pending.
    var hasPartialFrame: Bool { !buffer.isEmpty }

    mutating func feed(_ bytes: Data) throws -> [Data] {
        buffer.append(bytes)
        var out: [Data] = []
        while buffer.count >= 4 {
            let s = buffer.startIndex
            let declared = buffer[s..<s + 4].reduce(0) { ($0 << 8) | Int($1) }
            guard declared <= maxBytes else { throw TradeFrameError.tooLarge(declared: declared) }
            guard buffer.count >= 4 + declared else { break }
            out.append(Data(buffer[s + 4..<s + 4 + declared]))
            buffer = Data(buffer[(s + 4 + declared)...])
        }
        return out
    }
}
