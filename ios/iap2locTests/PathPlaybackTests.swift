import XCTest
@testable import iap2loc

final class PathPlaybackTests: XCTestCase {
    func testPathWaitsForActivationAndPausesWithoutElapsedCatchup() {
        var now: Int64 = 0
        let target = LocationTarget(latitude: 0, longitude: 0, clock: { now })
        target.apply(TargetUpdate(mode: .path, route: [RouteVertex(GeoPoint(0, 0)), RouteVertex(GeoPoint(0, 0.01))],
                                  pathSpeedMps: 10, pathLoop: false))
        now = 30_000
        XCTAssertEqual(target.snapshot().pathTravelledMeters, 0)
        XCTAssertEqual(target.next().speedMetersPerSecond, 0)
        target.setPathActive(true)
        now += 10_000
        XCTAssertEqual(target.snapshot().pathTravelledMeters, 100, accuracy: 0.01)
        target.setPathActive(false)
        now += 100_000
        XCTAssertEqual(target.snapshot().pathTravelledMeters, 100, accuracy: 0.01)
        target.setPathActive(true)
        now += 5_000
        XCTAssertEqual(target.snapshot().pathTravelledMeters, 150, accuracy: 0.01)
        now += 1_000_000
        XCTAssertEqual(target.next().longitude, 0.01, accuracy: 1e-8)
        XCTAssertEqual(target.next().speedMetersPerSecond, 0)
    }

    func testSpeedJitterIsBoundedAndMovementUsesTheSameSpeed() {
        var now: Int64 = 0
        var value = 0.0
        let target = LocationTarget(latitude: 0, longitude: 0, clock: { now }, random: { value })
        target.apply(TargetUpdate(mode: .path, route: [RouteVertex(GeoPoint(0, 0)), RouteVertex(GeoPoint(0, 1))],
                                  pathSpeedMps: 10, pathSpeedJitterMps: 2))
        target.setPathActive(true)
        XCTAssertEqual(target.next().speedMetersPerSecond, 8)
        now = 1000
        value = 1
        XCTAssertEqual(target.next().speedMetersPerSecond, 12)
        XCTAssertEqual(target.snapshot().pathTravelledMeters, 8, accuracy: 0.01)
        now = 1500
        XCTAssertEqual(target.snapshot().pathTravelledMeters, 14, accuracy: 0.01)
        target.apply(TargetUpdate(pathSpeedJitterMps: 0))
        XCTAssertEqual(target.next().speedMetersPerSecond, 10)
        XCTAssertEqual(target.snapshot().pathTravelledMeters, 14, accuracy: 0.01)
    }

    func testTimedGPXAlsoWaitsAndPauses() {
        var now: Int64 = 0
        let target = LocationTarget(latitude: 0, longitude: 0, clock: { now })
        target.apply(TargetUpdate(mode: .path,
            route: [RouteVertex(GeoPoint(0, 0), 100), RouteVertex(GeoPoint(0, 0.01), 200)], pathLoop: false))
        now = 30_000
        XCTAssertEqual(target.next().longitude, 0)
        target.setPathActive(true)
        now += 50_000
        XCTAssertEqual(target.next().longitude, 0.005, accuracy: 1e-7)
        target.setPathActive(false)
        now += 100_000
        XCTAssertEqual(target.next().longitude, 0.005, accuracy: 1e-7)
        XCTAssertEqual(target.next().speedMetersPerSecond, 0)
    }
}

@MainActor
final class ConsoleStateTests: XCTestCase {
    private func withModel(_ body: (AppModel) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "iap2loc-tests-" + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: directory); store.removePersistentDomain(forName: suite) }
        let model = AppModel(documentsDirectory: directory, appSettings: AppSettings(store: store), startServices: false)
        try body(model)
    }

    func testStartsUnselectedAndClearedRouteIsNotReused() throws {
        try withModel { model in
            XCTAssertFalse(model.targetSelected)
            model.setMode(.path)
            model.addRoutePoint(latitude: 31, longitude: 121)
            model.addRoutePoint(latitude: 31.01, longitude: 121.01)
            XCTAssertEqual(model.target.pathTravelledMeters, 0)
            model.clearTarget()
            XCTAssertTrue(model.route.isEmpty)
            XCTAssertFalse(model.targetSelected)
            model.addRoutePoint(latitude: 32, longitude: 122)
            XCTAssertEqual(model.route.map(\.point), [GeoPoint(32, 122)])
            model.undoRoutePoint()
            XCTAssertFalse(model.targetSelected)
        }
    }

    func testClosingRouteUsesExactStartAndUndoKeepsOtherVertices() throws {
        try withModel { model in
            for point in [GeoPoint(31, 121), GeoPoint(31, 121.01), GeoPoint(31.01, 121.01)] {
                model.addRoutePoint(latitude: point.latitude, longitude: point.longitude)
            }
            model.closeRoute()
            XCTAssertEqual(model.route.count, 4)
            XCTAssertEqual(model.route.first, model.route.last)
            model.undoRoutePoint()
            XCTAssertEqual(model.route.count, 3)
            XCTAssertNotEqual(model.route.first, model.route.last)
        }
    }

    func testFavoriteSelectionAndTwoTapRemoval() throws {
        try withModel { model in
            model.setPoint(latitude: 31, longitude: 121)
            model.addFavorite(name: "测试收藏")
            let favorite = try XCTUnwrap(model.currentFavorite)
            model.setPoint(latitude: 32, longitude: 122)
            XCTAssertNil(model.currentFavorite)
            model.useFavorite(favorite)
            XCTAssertEqual(model.currentFavorite?.id, favorite.id)
            model.requestFavoriteRemoval()
            XCTAssertEqual(model.toast, "再点一次取消收藏")
            XCTAssertEqual(model.favorites.count, 1)
            model.requestFavoriteRemoval()
            XCTAssertNil(model.currentFavorite)
            XCTAssertTrue(model.favorites.isEmpty)
        }
    }
}
