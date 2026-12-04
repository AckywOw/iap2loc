import Foundation
import XCTest
import CryptoKit
import Security
@testable import iap2loc

final class TestBundleToken {}

enum Fixtures {
    /// The reference vectors generated from Protocol/*.cs. CI regenerates the same file before the
    /// tests run, so a drifting C# protocol fails here instead of in a release.
    static func vectors() throws -> [String: Any] {
        let bundle = Bundle(for: TestBundleToken.self)
        var url = bundle.url(forResource: "csharp-vectors", withExtension: "json")
        if url == nil, let override = ProcessInfo.processInfo.environment["IAP2LOC_GOLDEN_VECTORS"] {
            url = URL(fileURLWithPath: override)
        }
        guard let url else { throw XCTSkip("csharp-vectors.json is not in the test bundle") }
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "iap2loc.tests", code: 1, userInfo: [NSLocalizedDescriptionKey: "vectors are not a JSON object"])
        }
        return root
    }

    static func number(_ node: Any?, _ key: String) -> Double? {
        guard let dictionary = node as? [String: Any] else { return nil }
        if let value = dictionary[key] as? Double { return value }
        if let value = dictionary[key] as? Int { return Double(value) }
        if let value = dictionary[key] as? NSNumber { return value.doubleValue }
        return nil
    }

    static func text(_ node: Any?, _ key: String) -> String? {
        (node as? [String: Any])?[key] as? String
    }

    static func list(_ root: [String: Any], _ key: String) -> [[String: Any]] {
        (root[key] as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
    }

    static func close(_ expected: Double?, _ actual: Double?, _ message: String,
                      accuracy: Double = 0, file: StaticString = #filePath, line: UInt = #line) {
        guard let expected, let actual else {
            XCTAssertEqual(expected, actual, message, file: file, line: line)
            return
        }
        let tolerance = accuracy > 0 ? accuracy : 1e-9 * max(1, abs(expected))
        XCTAssertEqual(expected, actual, accuracy: tolerance, message, file: file, line: line)
    }
}

enum TestKeys {
    static func derTLV(_ tag: UInt8, _ value: Bytes) -> Bytes {
        var output = Bytes([tag])
        let count = value.count
        if count < 0x80 {
            output.append(UInt8(count))
        } else if count <= 0xFF {
            output.append(contentsOf: [0x81, UInt8(count)])
        } else {
            output.append(contentsOf: [0x82, UInt8((count >> 8) & 0xFF), UInt8(count & 0xFF)])
        }
        output.append(contentsOf: value)
        return output
    }

    /// A PKCS#8 PrivateKeyInfo around the scalar CryptoKit generated.
    static func pkcs8(_ key: P256.Signing.PrivateKey) -> Bytes {
        let scalar = [UInt8](key.rawRepresentation)

        var ecPrivateKey = Bytes([0x02, 0x01, 0x01]) // INTEGER 1
        ecPrivateKey.append(contentsOf: derTLV(0x04, scalar))

        var algorithm = derTLV(0x06, [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01])
        algorithm.append(contentsOf: derTLV(0x06, [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]))

        var body = Bytes([0x02, 0x01, 0x00]) // version 0
        body.append(contentsOf: derTLV(0x30, algorithm))
        body.append(contentsOf: derTLV(0x04, derTLV(0x30, ecPrivateKey)))
        return derTLV(0x30, body)
    }

    static func derSignature(fromP1363 signature: Bytes) -> Bytes {
        func integer(_ bytes: Bytes) -> Bytes {
            var value = bytes
            while value.count > 1 && value.first == 0 { value.removeFirst() }
            if let first = value.first, first & 0x80 != 0 { value.insert(0, at: 0) }
            return derTLV(0x02, value)
        }
        let body = integer(Array(signature[0..<32])) + integer(Array(signature[32..<64]))
        return derTLV(0x30, body)
    }

    static func publicKey(_ key: P256.Signing.PrivateKey) -> (SecKey?, String) {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits: 256,
        ]
        var error: Unmanaged<CFError>?
        let created = SecKeyCreateWithData(key.publicKey.x963Representation as CFData,
                                           attributes as CFDictionary, &error)
        let detail = error?.takeRetainedValue().localizedDescription ?? "no error"
        return (created, detail)
    }

    static func verify(_ signature: Bytes, digest: Bytes, key: P256.Signing.PrivateKey) -> (Bool, String) {
        let (publicKey, createDetail) = publicKey(key)
        guard let publicKey else { return (false, "SecKeyCreateWithData failed: \(createDetail)") }
        var error: Unmanaged<CFError>?
        let valid = SecKeyVerifySignature(publicKey,
                                          .ecdsaSignatureDigestX962SHA256,
                                          Data(digest) as CFData,
                                          Data(derSignature(fromP1363: signature)) as CFData,
                                          &error)
        let detail = error?.takeRetainedValue().localizedDescription ?? "no error"
        return (valid, "SecKeyVerifySignature returned \(valid): \(detail)")
    }
}

/// One end of an in-memory byte stream, so two Iap2Links can talk without a socket.
final class BytePipe {
    private let condition = NSCondition()
    private var bytes: [UInt8] = []
    private var closed = false

    func append(_ data: [UInt8]) {
        condition.lock()
        bytes.append(contentsOf: data)
        condition.broadcast()
        condition.unlock()
    }

    /// Blocks until data arrives. Returns an empty array only once the pipe is closed.
    func read(maxLength: Int) -> [UInt8] {
        condition.lock()
        defer { condition.unlock() }
        while bytes.isEmpty && !closed {
            condition.wait(until: Date(timeIntervalSinceNow: 0.05))
        }
        guard !bytes.isEmpty else { return [] }
        let count = min(maxLength, bytes.count)
        let chunk = Array(bytes[0..<count])
        bytes.removeFirst(count)
        return chunk
    }

    func close() {
        condition.lock()
        closed = true
        condition.broadcast()
        condition.unlock()
    }
}

final class InMemoryTransport: Transport {
    private let incoming: BytePipe
    private let outgoing: BytePipe
    let describe: String
    let markerAlreadyExchanged: Bool

    init(incoming: BytePipe, outgoing: BytePipe, describe: String,
         markerAlreadyExchanged: Bool = false) {
        self.incoming = incoming
        self.outgoing = outgoing
        self.describe = describe
        self.markerAlreadyExchanged = markerAlreadyExchanged
    }

    func read(maxLength: Int) throws -> Bytes { incoming.read(maxLength: maxLength) }

    func write(_ bytes: Bytes) throws { outgoing.append(bytes) }

    func close() {
        incoming.close()
        outgoing.close()
    }
}

enum Pipe {
    static func pair() -> (Transport, Transport) {
        pair(markerAlreadyExchanged: false)
    }

    /// `markerAlreadyExchanged` models a transport whose probe already consumed the detect echo.
    static func pair(markerAlreadyExchanged: Bool) -> (Transport, Transport) {
        let leftToRight = BytePipe()
        let rightToLeft = BytePipe()
        return (
            InMemoryTransport(incoming: rightToLeft, outgoing: leftToRight,
                              describe: "memory-a", markerAlreadyExchanged: markerAlreadyExchanged),
            InMemoryTransport(incoming: leftToRight, outgoing: rightToLeft, describe: "memory-b")
        )
    }
}
