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

    func testLowSNormalisation() {
        let order = MfiSigner.p256Order
        XCTAssertEqual(order.count, 32)

        // s = n - 1 is above n/2, so the high-S form must flip to n - s = 1.
        var s = order
        s[31] = 0x50
        let high = Array(repeating: 1 as UInt8, count: 32) + s
        let normalised = MfiSigner.normalizeLowS(high)
        XCTAssertEqual(normalised.count, 64)
        XCTAssertEqual(normalised[63], 1)
        XCTAssertTrue(normalised[32..<63].allSatisfy { $0 == 0 })

        // An already low S is returned unchanged.
        let low = Array(repeating: 2 as UInt8, count: 64)
        XCTAssertEqual(MfiSigner.normalizeLowS(low), low)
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
