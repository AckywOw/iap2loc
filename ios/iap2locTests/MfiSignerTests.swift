import Foundation
import XCTest
import CryptoKit
import Security
@testable import iap2loc

final class MfiSignerTests: XCTestCase {
    func testPkcs8ScalarAndSignatureRoundTrip() throws {
        let key = P256.Signing.PrivateKey()
        let material = TestKeys.pkcs8(key)

        let signer = try MfiSigner.fromMaterial(pk8: material, certificate: [0x30, 0x00])
        XCTAssertEqual(signer.certificate, [0x30, 0x00])
        XCTAssertEqual(signer.keyBits, 256)

        var digest = Bytes(repeating: 0, count: 32)
        for index in digest.indices { digest[index] = UInt8((index * 7 + 3) & 0xFF) }

        let signature = try signer.signChallenge(digest)
        XCTAssertEqual(signature.count, 64)
        let (valid, detail) = TestKeys.verify(signature, digest: digest, key: key)
        XCTAssertTrue(valid, detail)
    }

    func testChallengeLengthIsEnforced() throws {
        let key = P256.Signing.PrivateKey()
        let signer = try MfiSigner.fromMaterial(pk8: TestKeys.pkcs8(key), certificate: [])
        XCTAssertThrowsError(try signer.signChallenge(Bytes(repeating: 0, count: 20)))
    }

    /// The P-256 half order, written out here so the test does not borrow the implementation's own
    /// constant when deciding whether a signature is low-S.
    private let halfOrder: Bytes = [
        0x7F, 0xFF, 0xFF, 0xFF, 0x80, 0x00, 0x00, 0x00,
        0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        0xDE, 0x73, 0x7D, 0x56, 0xD3, 0x8B, 0xCF, 0x42,
        0x79, 0xDC, 0xE5, 0x61, 0x7E, 0x31, 0x92, 0xA8,
    ]

    func testSignaturesAreLowS() throws {
        let key = P256.Signing.PrivateKey()
        let signer = try MfiSigner.fromMaterial(pk8: TestKeys.pkcs8(key), certificate: [])

        for round in 0..<24 {
            var digest = Bytes(repeating: 0, count: 32)
            for index in digest.indices { digest[index] = UInt8((index * 13 + round * 29) & 0xFF) }

            let der = try signer.signDigestDER(digest)
            let raw = try MfiSigner.derToP1363(der, width: 32)
            XCTAssertEqual(raw.count, 64)
            XCTAssertFalse(Array(raw[32..<64]).allSatisfy { $0 == 0 }, "raw S is zero in round \(round): \(der.hex)")

            let normalized = MfiSigner.normalizeLowS(raw)
            XCTAssertFalse(halfOrder.lexicographicallyPrecedes(Array(normalized[32..<64])),
                           "round \(round) normalizeLowS left a high S: raw=\(raw.hex) norm=\(normalized.hex)")

            let signed = try signer.signChallenge(digest)
            XCTAssertEqual(signed.count, 64)
            XCTAssertFalse(halfOrder.lexicographicallyPrecedes(Array(signed[32..<64])),
                           "round \(round) signChallenge left a high S: \(signed.hex)")
        }
    }

    func testDerToP1363PadsLeadingZeros() throws {
        // 0x01 and 0x02 as INTEGERs must end up right-aligned in 32-byte fields.
        let r: Bytes = [0x01]
        let s: Bytes = [0x00, 0x02]
        let body = TestKeys.derTLV(0x02, r) + TestKeys.derTLV(0x02, s)
        let der = TestKeys.derTLV(0x30, body)

        let signature = try MfiSigner.derToP1363(der, width: 32)
        XCTAssertEqual(signature.count, 64)
        XCTAssertEqual(signature[31], 0x01)
        XCTAssertEqual(signature[63], 0x02)
        XCTAssertEqual(signature[0..<31].reduce(0) { $0 + $1 }, 0)
    }

    func testSec1KeyIsRejectedWithAHint() {
        let pem = Array("-----BEGIN EC PRIVATE KEY-----\nAAAA\n-----END EC PRIVATE KEY-----\n".utf8)
        XCTAssertThrowsError(try MfiSigner.importKey(pem)) { error in
            XCTAssertTrue(error.localizedDescription.lowercased().contains("pkcs8"))
        }
    }

    func testIdentityInspectorRejectsAContainerWithoutCertificates() {
        let key = P256.Signing.PrivateKey()
        XCTAssertThrowsError(try IdentityInspector.inspect(pk8: TestKeys.pkcs8(key), p7b: [0x30, 0x00]))
    }
}
