import XCTest
@testable import iap2loc

final class CoordinateInputTests: XCTestCase {
    func testCommaChineseCommaAndWhitespace() {
        for text in ["31.2304,121.4737", "31.2304，121.4737", " 31.2304\n121.4737 "] {
            XCTAssertEqual(CoordinateInput.parse(text)?.latitude, 31.2304)
            XCTAssertEqual(CoordinateInput.parse(text)?.longitude, 121.4737)
        }
    }

    func testZeroAndBoundaryCoordinatesAreValid() {
        XCTAssertEqual(CoordinateInput.parse("0,0")?.latitude, 0)
        XCTAssertEqual(CoordinateInput.parse("-90,180")?.longitude, 180)
    }

    func testInvalidTokensCannotBeSilentlyDropped() {
        for text in ["31.23 invalid 121.47", "31.23,121.47,1", "31.23", "", "91,0", "0,-181", "nan,0", "0,inf"] {
            XCTAssertNil(CoordinateInput.parse(text), text)
        }
    }
}
