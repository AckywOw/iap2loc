import Foundation
import XCTest
import CryptoKit
@testable import iap2loc

/// Drives the whole accessory stack against a fake phone on an in-memory pipe: marker exchange,
/// rate negotiation, identification, MFi authentication, subscription and NMEA streaming.
final class AccessoryFlowTests: XCTestCase {
    func testAccessoryIdentifiesAuthenticatesAndStreams() throws {
        let key = P256.Signing.PrivateKey()
        let signer = try MfiSigner.fromMaterial(pk8: TestKeys.pkcs8(key), certificate: [0x30, 0x03, 0x02, 0x01, 0x00])
        let (accessoryTransport, phoneTransport) = Pipe.pair()

        let target = LocationTarget(latitude: 31.2304, longitude: 121.4737)
        let accessoryLink = Iap2Link(transport: accessoryTransport, initiate: true, role: "accessory")
        let session = LocationSession(
            link: accessoryLink,
            target: target,
            identity: AccessoryProfile.standard.toIdentity(),
            signer: signer,
            intervalMs: 50,
            transportComponent: .usb
        )
        let phoneLink = Iap2Link(transport: phoneTransport, initiate: false, role: "phone")

        var challenge = Bytes(repeating: 0, count: 32)
        for index in challenge.indices { challenge[index] = UInt8((index * 5 + 11) & 0xFF) }

        let identified = expectation(description: "identification accepted")
        let authenticated = expectation(description: "authentication succeeded")
        let streamed = expectation(description: "location frames")
        streamed.expectedFulfillmentCount = 3
        streamed.assertForOverFulfill = false

        phoneLink.ready.add {
            phoneLink.send(0x1D00)
        }

        phoneLink.csmReceived.add { message in
            switch message.messageId {
            case 0x1D01:
                if message.parameters[22] != nil && message.parameters[16] != nil {
                    identified.fulfill()
                }
                phoneLink.send(0x1D02)
                phoneLink.send(0xAA00)

            case 0xAA01:
                phoneLink.send(0xAA02, Csm.param(0, challenge))

            case 0xAA03:
                if let signature = message.parameters[0],
                   TestKeys.verify(signature, digest: challenge, key: key).0 {
                    authenticated.fulfill()
                }
                phoneLink.send(0xAA05)
                phoneLink.send(
                    0xFFFA,
                    Csm.param(1, []),
                    Csm.param(2, []),
                    Csm.param(0x8001, Bytes.be32(50)),
                    Csm.param(0x8002, Bytes.be32(50))
                )

            case 0xFFFB:
                streamed.fulfill()

            default:
                break
            }
        }

        accessoryLink.start()
        phoneLink.start()

        wait(for: [identified, authenticated, streamed], timeout: 30)

        XCTAssertEqual(session.identification, .accepted)
        XCTAssertTrue(session.authenticated)
        XCTAssertTrue(session.isSubscribed)
        XCTAssertGreaterThanOrEqual(session.messagesPushed, 3)

        session.close()
        accessoryLink.close()
        phoneLink.close()
    }
}
