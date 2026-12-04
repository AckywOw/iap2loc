import Foundation
import XCTest
@testable import iap2loc

/// Byte-for-byte and number-for-number parity with the desktop C# implementation. The reference
/// file comes from android/tools/golden-vectors (`dotnet run -- vectors`), run against Protocol/*.cs.
final class GoldenVectorsTests: XCTestCase {
    private var vectors: [String: Any] = [:]

    private let identity = AccessoryIdentity(
        name: "iAP2 Loc 7F3A", model: "Loc1,1", manufacturer: "carplay-loc",
        serial: "LC00A1B2C3D4E5", firmware: "0.1.0", hardware: "1.0"
    )

    override func setUpWithError() throws {
        vectors = try Fixtures.vectors()
    }

    func testCsmEncodingMatches() {
        let encoded = Csm.encode(0x1D01, parameters: [Csm.param(0, [1, 2, 3]), Csm.param(5, [])])
        XCTAssertEqual(encoded.hex, vectors["csm"] as? String ?? "")
    }

    func testIdentificationMatches() {
        let adapter: Bytes = [0x3C, 0x22, 0xFB, 0x01, 0x02, 0x03]
        XCTAssertEqual(Identification.build(identity, bluetoothAdapter: adapter).hex,
                       vectors["identificationWithAdapter"] as? String ?? "")
        XCTAssertEqual(Identification.build(identity, bluetoothAdapter: nil).hex,
                       vectors["identificationWithoutAdapter"] as? String ?? "")
    }

    func testVirtualIdentificationMatchesTheEndpointDocument() throws {
        let payload = Identification.buildVirtual(identity)
        let parameters = try Csm.parseParams(payload, start: 0, count: payload.count)

        XCTAssertEqual(parameters[6] ?? [], [0xFF, 0xFB])
        XCTAssertEqual(parameters[7] ?? [], [0xFF, 0xFA, 0xFF, 0xFC])
        XCTAssertEqual(parameters[8] ?? [], [0])
        XCTAssertEqual(parameters[9] ?? [], [0, 0])

        let transport = try XCTUnwrap(parameters[16])
        let location = try XCTUnwrap(parameters[22])
        XCTAssertTrue(transport.contains(0x4C)) // "Location Transport"
        XCTAssertTrue(location.contains(0x47))  // "GPS"

        let nested = try Csm.parseParams(transport, start: 0, count: transport.count)
        XCTAssertEqual(String(bytes: (nested[1] ?? []).dropLast(), encoding: .utf8), "Location Transport")
    }

    func testTheVirtualEndpointDeclaresUsbAndNeverBluetooth() throws {
        let payload = Identification.build(identity, component: .usb)
        let parameters = try Csm.parseParams(payload, start: 0, count: payload.count)

        let usb = try XCTUnwrap(parameters[16], "component 16 is mandatory for iOS")
        XCTAssertNil(parameters[17], "iOS has no Bluetooth link, so 17 must never be declared")
        XCTAssertNotNil(parameters[22], "the location component is what makes iOS subscribe")

        let nested = try Csm.parseParams(usb, start: 0, count: usb.count)
        XCTAssertEqual(nested[0] ?? [], [0, 0])
        let name = try XCTUnwrap(nested[1])
        XCTAssertEqual(String(bytes: name.dropLast(), encoding: .utf8), "usb")
    }

    func testNmeaMatches() throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        for testCase in Fixtures.list(vectors, "nmea") {
            let latitude = try XCTUnwrap(Fixtures.number(testCase, "lat"))
            let longitude = try XCTUnwrap(Fixtures.number(testCase, "lon"))
            let text = try XCTUnwrap(Fixtures.text(testCase, "utc"))
            let utc = try XCTUnwrap(formatter.date(from: text), "cannot parse \(text)")

            let encoded = Nmea.encode(
                latitude: latitude,
                longitude: longitude,
                altitudeMeters: Fixtures.number(testCase, "alt"),
                bearingDegrees: Fixtures.number(testCase, "bearing"),
                speedMetersPerSecond: Fixtures.number(testCase, "speed"),
                accuracyMeters: Fixtures.number(testCase, "accuracy"),
                quality: Int(try XCTUnwrap(Fixtures.number(testCase, "quality"))),
                satellites: Int(try XCTUnwrap(Fixtures.number(testCase, "satellites"))),
                utc: utc
            )

            XCTAssertEqual(encoded, Fixtures.text(testCase, "text") ?? "", "NMEA for \(testCase)")
        }
    }

    func testGeoMatches() {
        for testCase in Fixtures.list(vectors, "geo") {
            guard let a = (testCase["a"] as? [Double]), let b = (testCase["b"] as? [Double]),
                  a.count == 2, b.count == 2 else {
                XCTFail("malformed geo case \(testCase)")
                continue
            }
            let from = GeoPoint(a[0], a[1])
            let to = GeoPoint(b[0], b[1])
            Fixtures.close(Fixtures.number(testCase, "distance"), Geo.distance(from, to), "distance \(a) → \(b)")
            Fixtures.close(Fixtures.number(testCase, "bearing"), Geo.bearing(from, to), "bearing \(a) → \(b)")
        }

        for testCase in Fixtures.list(vectors, "offset") {
            guard let distance = Fixtures.number(testCase, "distance"),
                  let angle = Fixtures.number(testCase, "angle") else { continue }
            let moved = Geo.offset(GeoPoint(31.2304, 121.4737), distance: distance, angle: angle)
            Fixtures.close(Fixtures.number(testCase, "lat"), moved.latitude, "offset latitude")
            Fixtures.close(Fixtures.number(testCase, "lon"), moved.longitude, "offset longitude")
        }

        for testCase in Fixtures.list(vectors, "longitudes") {
            guard let input = Fixtures.number(testCase, "input") else { continue }
            Fixtures.close(Fixtures.number(testCase, "output"), Geo.normalizeLongitude(input), "normalize \(input)")
        }
    }

    func testRouteSamplingMatches() throws {
        let route = RoutePath([
            RouteVertex(GeoPoint(31.2304, 121.4737, 5), 1000),
            RouteVertex(GeoPoint(31.2314, 121.4747, 9), 1060),
            RouteVertex(GeoPoint(31.2334, 121.4747, nil), 1200),
            RouteVertex(GeoPoint(31.2334, 121.4797, 20), 1500),
        ])

        let expected = try XCTUnwrap(vectors["route"] as? [String: Any])
        Fixtures.close(Fixtures.number(expected, "length"), route.lengthMeters, "route length")
        Fixtures.close(Fixtures.number(expected, "duration"), route.durationSeconds, "route duration")

        func check(_ name: String, _ sample: (Double) -> RouteSample) {
            for testCase in Fixtures.list(expected, name) {
                guard let input = Fixtures.number(testCase, "input") else { continue }
                let actual = sample(input)
                Fixtures.close(Fixtures.number(testCase, "lat"), actual.point.latitude, "\(name)(\(input)) latitude")
                Fixtures.close(Fixtures.number(testCase, "lon"), actual.point.longitude, "\(name)(\(input)) longitude")
                Fixtures.close(Fixtures.number(testCase, "alt"), actual.point.altitude, "\(name)(\(input)) altitude")
                Fixtures.close(Fixtures.number(testCase, "bearing"), actual.bearing, "\(name)(\(input)) bearing")
                Fixtures.close(Fixtures.number(testCase, "speed"), actual.speedMetersPerSecond, "\(name)(\(input)) speed")
                Fixtures.close(Fixtures.number(testCase, "distance"), actual.distanceMeters, "\(name)(\(input)) distance")
            }
        }

        check("at") { route.at($0) }
        check("atTime") { route.atTime($0, loop: true) }
        check("atTimeNoLoop") { route.atTime($0, loop: false) }
    }

    func testFixedFormattingMatchesTheOtherBuilds() {
        // C's printf would print 58.2 and 45.00 here; every other build prints 58.3 and 45.01.
        XCTAssertEqual(Nmea.fixed(58.25, 1), "58.3")
        XCTAssertEqual(Nmea.fixed(45.005, 2), "45.01")
        XCTAssertEqual(Nmea.fixed(0.05, 1), "0.1")
        XCTAssertEqual(Nmea.fixed(-0.0001, 1), "-0.0")
        XCTAssertEqual(Nmea.fixed(0, 4), "0.0000")
        XCTAssertEqual(Nmea.fixed(8848.86, 1), "8848.9")
        XCTAssertEqual(Nmea.fixed(59.99999, 4), "60.0000")
    }
}
