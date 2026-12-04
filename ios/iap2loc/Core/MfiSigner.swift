import Foundation
import CryptoKit
import Security

enum MfiError: LocalizedError {
    case materialMissing(String)
    case importFailed(String)
    case unsupportedCurve(String)
    case challengeLength(Int)
    case signingFailed(String)
    case der(String)

    var errorDescription: String? {
        switch self {
        case let .materialMissing(path):
            return "MFi material missing: expected \(path)"
        case let .importFailed(reason):
            return "cannot import identity.pk8: \(reason)"
        case let .unsupportedCurve(curve):
            return "MFi 3.0 expects a P-256 key, got \(curve)"
        case let .challengeLength(length):
            return "MFi 3.0 challenge must be 32 bytes, got \(length); the phone may be using MFi 2.0C (RSA/SHA-1), which this implementation does not support"
        case let .signingFailed(reason):
            return "cannot sign the challenge: \(reason)"
        case let .der(reason):
            return "malformed DER: \(reason)"
        }
    }
}

/// MFi authentication 3.0: the accessory holds a P-256 key (identity.pk8) and its certificate
/// chain (certificate.p7b). The phone sends a 32-byte challenge; the accessory answers with a
/// 64-byte r||s ECDSA signature over that challenge.
///
/// This project does not ship any authentication material.
final class MfiSigner {
    static let keyFile = "identity.pk8"
    static let certificateFile = "certificate.p7b"

    private let key: SecKey
    let certificate: Bytes

    /// 256 for every key this class accepts; exposed for the identity report.
    var keyBits: Int { SecKeyGetBlockSize(key) * 8 }

    private init(key: SecKey, certificate: Bytes) {
        self.key = key
        self.certificate = certificate
    }

    static func load(directory: URL) throws -> MfiSigner {
        let keyURL = directory.appendingPathComponent(keyFile)
        let certificateURL = directory.appendingPathComponent(certificateFile)
        guard FileManager.default.fileExists(atPath: keyURL.path),
              FileManager.default.fileExists(atPath: certificateURL.path) else {
            throw MfiError.materialMissing("\(keyURL.path) and \(certificateURL.path)")
        }
        return try fromMaterial(pk8: [UInt8](Data(contentsOf: keyURL)),
                                certificate: [UInt8](Data(contentsOf: certificateURL)))
    }

    /// Builds a signer from in-memory material.
    static func fromMaterial(pk8: Bytes, certificate: Bytes) throws -> MfiSigner {
        let key = try importKey(pk8)
        return MfiSigner(key: key, certificate: certificate)
    }

    /// Reads the P-256 scalar out of a PKCS#8 DER key and builds the Security-framework key.
    static func importKey(_ pk8: Bytes) throws -> SecKey {
        if let text = String(bytes: pk8.prefix(64), encoding: .ascii), text.contains("EC PRIVATE KEY") {
            throw MfiError.importFailed("this is a SEC1 key (BEGIN EC PRIVATE KEY); convert it with openssl pkcs8 -topk8 -nocrypt")
        }

        let scalar = try parsePkcs8(pk8)
        let p256: P256.Signing.PrivateKey
        do {
            p256 = try P256.Signing.PrivateKey(rawRepresentation: Data(scalar))
        } catch {
            throw MfiError.importFailed("not a valid P-256 private key (\(error))")
        }

        // X9.63 private keys are 0x04 || X || Y || K; CryptoKit derives X and Y from the scalar.
        var combined = Bytes(p256.publicKey.x963Representation)
        combined.append(contentsOf: scalar)

        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits: 256,
        ]
        guard let key = SecKeyCreateWithData(Data(combined) as CFData, attributes as CFDictionary, &error) else {
            let reason = error?.takeRetainedValue().localizedDescription ?? "SecKeyCreateWithData failed"
            throw MfiError.importFailed(reason)
        }
        return key
    }

    /// Signs the challenge as a digest. The result is low-S so it looks like a coprocessor signature.
    func signChallenge(_ challenge: Bytes) throws -> Bytes {
        guard challenge.count == 32 else { throw MfiError.challengeLength(challenge.count) }
        let der = try signDigestDER(challenge)
        return try MfiSigner.normalizeLowS(MfiSigner.derToP1363(der, width: 32))
    }

    /// DER signature over an already-hashed digest, which is what the Security framework expects.
    func signDigestDER(_ digest: Bytes) throws -> Bytes {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            key,
            .ecdsaSignatureDigestX962SHA256,
            Data(digest) as CFData,
            &error
        ) else {
            let reason = error?.takeRetainedValue().localizedDescription ?? "SecKeyCreateSignature failed"
            throw MfiError.signingFailed(reason)
        }
        return [UInt8](signature as Data)
    }

    static let p256Order: Bytes = [
        0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00,
        0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17, 0x9E, 0x84,
        0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x51,
    ]

    /// DER SEQUENCE { INTEGER r, INTEGER s } to fixed-width r||s.
    static func derToP1363(_ der: Bytes, width: Int) throws -> Bytes {
        var offset = 0
        let sequence = try Der.read(der, &offset)
        guard sequence.tag == 0x30 else { throw MfiError.der("ECDSA signature: SEQUENCE expected") }

        var inner = 0
        let r = try Der.read(sequence.value, &inner)
        let s = try Der.read(sequence.value, &inner)
        guard r.tag == 0x02, s.tag == 0x02 else { throw MfiError.der("ECDSA signature: INTEGER expected") }

        var result = Bytes(repeating: 0, count: width * 2)
        for (slot, integer) in [r.value, s.value].enumerated() {
            var trimmed = integer
            while trimmed.count > 1 && trimmed.first == 0 { trimmed.removeFirst() }
            guard trimmed.count <= width else { throw MfiError.der("ECDSA signature component too long") }
            let start = slot * width + width - trimmed.count
            for (index, byte) in trimmed.enumerated() {
                result[start + index] = byte
            }
        }
        return result
    }

    static func normalizeLowS(_ signature: Bytes) -> Bytes {
        guard signature.count == 64 else { return signature }

        let s = Array(signature[32..<64])
        guard compare(s, halfOrder()) > 0 else { return signature }

        // n - s, inline and fixed at 32 bytes: an ECDSA s is never zero, so a subtraction that
        // leaves the value untouched means the inputs were wrong, not that the signature is fine.
        var difference = Bytes(repeating: 0, count: 32)
        var borrow = 0
        for index in (0..<32).reversed() {
            let top = Int(p256Order[index]) - borrow
            let bottom = Int(s[index])
            if top >= bottom {
                difference[index] = UInt8(top - bottom)
                borrow = 0
            } else {
                difference[index] = UInt8(top + 256 - bottom)
                borrow = 1
            }
        }
        guard difference != p256Order else { return signature }
        return Array(signature[0..<32]) + difference
    }

    /// floor(n / 2), computed rather than typed out: one bad nibble here would corrupt every
    /// signature the accessory sends.
    private static func halfOrder() -> Bytes {
        var half = Bytes(repeating: 0, count: 32)
        for index in 0..<32 {
            let carry: UInt8 = index > 0 ? (p256Order[index - 1] & 1) << 7 : 0
            half[index] = (p256Order[index] >> 1) | carry
        }
        return half
    }

    private static func compare(_ a: Bytes, _ b: Bytes) -> Int {
        let count = max(a.count, b.count)
        for index in 0..<count {
            let left = index < a.count ? a[index] : 0
            let right = index < b.count ? b[index] : 0
            if left != right { return left < right ? -1 : 1 }
        }
        return 0
    }

    /// Big-endian right shift by one bit.
    private static func shiftRightOne(_ value: Bytes) -> Bytes {
        var result = value
        let count = value.count
        guard count > 0 else { return value }
        for index in 0..<count {
            var next: UInt8 = 0
            if index > 0 { next = (value[index - 1] & 1) << 7 }
            result[index] = (value[index] >> 1) | next
        }
        return result
    }

    /// Big-endian a - b, assuming a >= b.
    private static func subtract(_ a: Bytes, _ b: Bytes) -> Bytes {
        guard !a.isEmpty else { return a }
        var result = Bytes(repeating: 0, count: a.count)
        var borrow = 0
        for index in stride(from: a.count - 1, through: 0, by: -1) {
            let minuend = Int(a[index]) - borrow
            let subtrahend = index >= b.count ? Int(b[index]) : 0
            var difference = minuend - subtrahend
            if difference < 0 {
                difference += 256
                borrow = 1
            } else {
                borrow = 0
            }
            result[index] = UInt8(difference & 0xFF)
        }
        return result
    }

    /// PKCS#8 PrivateKeyInfo → ECPrivateKey → 32-byte scalar.
    static func parsePkcs8(_ der: Bytes) throws -> Bytes {
        var offset = 0
        let outer = try Der.read(der, &offset)
        guard outer.tag == 0x30 else { throw MfiError.importFailed("PKCS#8 SEQUENCE expected") }

        var inner = 0
        let version = try Der.read(outer.value, &inner)
        guard version.tag == 0x02 else { throw MfiError.importFailed("PKCS#8 version expected") }

        let algorithm = try Der.read(outer.value, &inner)
        guard algorithm.tag == 0x30 else { throw MfiError.importFailed("PKCS#8 algorithm expected") }

        var algorithmOffset = 0
        let keyOid = try Der.read(algorithm.value, &algorithmOffset)
        guard keyOid.tag == 0x06 else { throw MfiError.importFailed("PKCS#8 key algorithm OID expected") }
        guard Der.ecPublicKeyOid == keyOid.value else {
            throw MfiError.importFailed("not an EC key")
        }

        let curveOid = try Der.read(algorithm.value, &algorithmOffset)
        guard curveOid.tag == 0x06 else { throw MfiError.importFailed("PKCS#8 curve OID expected") }
        guard curveOid.value == Der.prime256v1Oid else {
            throw MfiError.unsupportedCurve(Der.oidName(curveOid.value))
        }

        let octets = try Der.read(outer.value, &inner)
        guard octets.tag == 0x04 else { throw MfiError.importFailed("PKCS#8 privateKey OCTET STRING expected") }

        // Inside the OCTET STRING is an ECPrivateKey SEQUENCE; a few encoders store the bare scalar.
        if octets.value.count == 32 {
            return octets.value
        }

        var ecOffset = 0
        let ec = try Der.read(octets.value, &ecOffset)
        guard ec.tag == 0x30 else { throw MfiError.importFailed("ECPrivateKey SEQUENCE expected") }

        var ecInner = 0
        _ = try Der.read(ec.value, &ecInner) // version
        let scalar = try Der.read(ec.value, &ecInner)
        guard scalar.tag == 0x04 else { throw MfiError.importFailed("ECPrivateKey OCTET STRING expected") }

        var bytes = scalar.value
        while bytes.count > 32 && bytes.first == 0 { bytes.removeFirst() }
        guard bytes.count == 32 else { throw MfiError.importFailed("expected a 32-byte scalar, got \(bytes.count)") }
        return bytes
    }
}

/// The minimum DER reader these files need: one TLV at a time, definite lengths only.
enum Der {
    static let ecPublicKeyOid: Bytes = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]
    static let prime256v1Oid: Bytes = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]
    static let signedDataOid: Bytes = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x02]

    struct TLV {
        var tag: UInt8
        var value: Bytes
        var raw: Bytes
    }

    static func oidName(_ oid: Bytes) -> String {
        if oid == prime256v1Oid { return "prime256v1" }
        return "OID " + oid.hex(separator: ".")
    }

    static func read(_ bytes: Bytes, _ offset: inout Int) throws -> TLV {
        let start = offset
        guard offset < bytes.count else { throw MfiError.der("unexpected end at \(offset)") }
        let tag = bytes[offset]
        offset += 1

        guard offset < bytes.count else { throw MfiError.der("missing length at \(offset)") }
        let first = Int(bytes[offset])
        offset += 1

        var length = first
        if first & 0x80 != 0 {
            let count = first & 0x7F
            guard count > 0, count <= 4 else { throw MfiError.der("unsupported length at \(offset)") }
            guard offset + count <= bytes.count else { throw MfiError.der("truncated length at \(offset)") }
            length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[offset])
                offset += 1
            }
        }

        guard length >= 0, offset + length <= bytes.count else {
            throw MfiError.der("value \(length) bytes overruns the buffer at \(offset)")
        }
        let value = Array(bytes[offset..<(offset + length)])
        offset += length
        return TLV(tag: tag, value: value, raw: Array(bytes[start..<offset]))
    }
}
