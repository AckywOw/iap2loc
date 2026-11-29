import Foundation

/// iAP2 control-session messages: 40 40 | length(2) | message id(2) | parameters.
/// Each parameter is length(2) | id(2) | data, where the length includes the four header bytes.
enum Csm {
    static let magic = 0x4040

    static func encode(_ messageId: Int, parameters: [Bytes]) -> Bytes {
        let length = 6 + parameters.reduce(0) { $0 + $1.count }
        var buffer = Bytes(repeating: 0, count: length)
        buffer[0] = 0x40
        buffer[1] = 0x40
        buffer[2] = UInt8((length >> 8) & 0xFF)
        buffer[3] = UInt8(length & 0xFF)
        buffer[4] = UInt8((messageId >> 8) & 0xFF)
        buffer[5] = UInt8(messageId & 0xFF)

        var offset = 6
        for parameter in parameters {
            for byte in parameter {
                buffer[offset] = byte
                offset += 1
            }
        }

        return buffer
    }

    static func encode(_ messageId: Int, _ parameters: Bytes...) -> Bytes {
        encode(messageId, parameters: parameters)
    }

    static func param(_ id: Int, _ data: Bytes) -> Bytes {
        let length = data.count + 4
        var buffer = Bytes(repeating: 0, count: length)
        buffer[0] = UInt8((length >> 8) & 0xFF)
        buffer[1] = UInt8(length & 0xFF)
        buffer[2] = UInt8((id >> 8) & 0xFF)
        buffer[3] = UInt8(id & 0xFF)
        for (index, byte) in data.enumerated() {
            buffer[4 + index] = byte
        }
        return buffer
    }

    /// Parses a parameter block into id → data. Later duplicates win, which is what iOS does.
    static func parseParams(_ buffer: Bytes, start: Int, count: Int) throws -> [Int: Bytes] {
        var result: [Int: Bytes] = [:]
        var offset = start
        let end = start + count
        while offset + 4 <= end {
            let length = buffer.u16(offset)
            if length < 4 || offset + length > end {
                throw CsmError.malformedParameter(offset: offset, length: length)
            }
            let id = buffer.u16(offset + 2)
            result[id] = buffer.sub(offset + 4, offset + length)
            offset += length
        }
        return result
    }
}

enum CsmError: LocalizedError {
    case malformedParameter(offset: Int, length: Int)

    var errorDescription: String? {
        switch self {
        case let .malformedParameter(offset, length):
            return "malformed iAP2 parameter at offset \(offset) (length \(length))"
        }
    }
}

/// Fluent builder for iAP2 parameter blocks, including nested groups.
final class CsmParams {
    private var stream = Bytes()

    @discardableResult
    func param(_ id: Int, _ data: Bytes) -> CsmParams {
        stream.append(contentsOf: Csm.param(id, data))
        return self
    }

    @discardableResult
    func u8(_ id: Int, _ value: Int) -> CsmParams { param(id, [UInt8(value & 0xFF)]) }

    @discardableResult
    func u16(_ id: Int, _ value: Int) -> CsmParams { param(id, Bytes.be16(value)) }

    /// iAP2 strings are NUL terminated, including the NMEA sentence payload.
    @discardableResult
    func str(_ id: Int, _ value: String) -> CsmParams { param(id, value.nullTerminated) }

    @discardableResult
    func void(_ id: Int) -> CsmParams { param(id, []) }

    @discardableResult
    func u16List(_ id: Int, _ values: [Int]) -> CsmParams { param(id, Bytes.u16List(values)) }

    @discardableResult
    func group(_ id: Int, _ body: (CsmParams) -> Void) -> CsmParams {
        let nested = CsmParams()
        body(nested)
        return param(id, nested.bytes())
    }

    func bytes() -> Bytes { stream }
}

/// Decoded message id plus its parameter table, as the phone sent it.
struct CsmMessage {
    let messageId: Int
    let parameters: [Int: Bytes]

    /// Log-friendly "0:12B, 22:28B" summary.
    var summary: String {
        parameters.keys.sorted().map { "\($0):\(parameters[$0]?.count ?? 0)B" }.joined(separator: ", ")
    }
}
