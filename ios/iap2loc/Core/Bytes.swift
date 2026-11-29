import Foundation

/// The protocol works on raw bytes; `Data` only appears at the transport and file boundaries.
typealias Bytes = [UInt8]

extension Array where Element == UInt8 {
    func u8(_ index: Int) -> Int { Int(self[index]) }

    func u16(_ index: Int) -> Int { (u8(index) << 8) | u8(index + 1) }

    func u32(_ index: Int) -> Int {
        (u8(index) << 24) | (u8(index + 1) << 16) | (u8(index + 2) << 8) | u8(index + 3)
    }

    func sub(_ start: Int, _ end: Int) -> Bytes {
        if start >= end || start < 0 || start >= count { return [] }
        return Array(self[start..<Swift.min(end, count)])
    }

    func sub(_ start: Int) -> Bytes { sub(start, count) }

    var hex: String { hex(separator: "") }

    func hex(separator: String) -> String {
        map { String(format: "%02X", $0) }.joined(separator: separator)
    }

    var data: Data { Data(self) }

    static func fromHex(_ text: String) -> Bytes? {
        let cleaned = text.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard cleaned.count % 2 == 0 else { return nil }
        var result = Bytes()
        result.reserveCapacity(cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            result.append(byte)
            index = next
        }
        return result
    }

    static func be16(_ value: Int) -> Bytes {
        [UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    static func be32(_ value: Int) -> Bytes {
        [UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    static func u16List(_ values: [Int]) -> Bytes {
        var result = Bytes()
        result.reserveCapacity(values.count * 2)
        for value in values {
            result.append(UInt8((value >> 8) & 0xFF))
            result.append(UInt8(value & 0xFF))
        }
        return result
    }
}

extension String {
    /// iAP2 strings are NUL terminated; the payload of a LocationInformation sentence is UTF-8.
    var nullTerminated: Bytes { Array(utf8) + [0] }
}

/// Hex dump with 16 bytes per line, for the protocol trace.
func hexDump(_ bytes: Bytes) -> String {
    guard !bytes.isEmpty else { return "" }
    var lines: [String] = []
    var offset = 0
    while offset < bytes.count {
        let end = min(offset + 16, bytes.count)
        let chunk = bytes[offset..<end].map { String(format: "%02X", $0) }.joined(separator: " ")
        lines.append(String(format: "%04X  %@", offset, chunk))
        offset = end
    }
    return lines.joined(separator: "\n")
}
