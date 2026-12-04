import XCTest
@testable import iap2loc

/// ios-iap2-virtual-endpoint.md §13.2: the detect marker may be exchanged exactly once. If a probe
/// already consumed the echo, the link has to open the negotiation instead of waiting for a second
/// marker; if it did not, the marker must go out before anything else.
final class LinkDetectTests: XCTestCase {
    func testATransportThatExchangedTheMarkerOpensWithSyn() throws {
        let (accessory, phone) = Pipe.pair(markerAlreadyExchanged: true)
        let link = Iap2Link(transport: accessory, initiate: true, role: "accessory")
        link.start()
        defer { link.close() }

        let header = try phone.read(maxLength: 9)
        XCTAssertEqual(header.count, 9, "the first write must be a complete link header")
        XCTAssertEqual(Array(header[0..<2]), [0xFF, 0x5A])
        XCTAssertEqual(header[4] & 0x80, 0x80, "expected the SYN flag")
        XCTAssertNotEqual(Array(header[0..<6]), Iap2Link.marker, "detect must not run twice")
    }

    func testAPlainTransportSendsTheMarkerFirst() throws {
        let (accessory, phone) = Pipe.pair()
        let link = Iap2Link(transport: accessory, initiate: true, role: "accessory")
        link.start()
        defer { link.close() }

        let marker = try phone.read(maxLength: 6)
        XCTAssertEqual(marker, Iap2Link.marker)
    }
}
