import XCTest
@testable import iap2loc

/// The console shows a location state, the diagnostics show an accessory state, and only this pure
/// mapping decides when one becomes the other. No endpoint or session is involved.
final class AccessoryStateTests: XCTestCase {
    private func snapshot(stage: SessionStage, error: String? = nil) -> SessionSnapshot {
        SessionSnapshot(id: "s1", label: "虚拟配件", stage: stage, link: "Normal", sent: 0,
                        error: error, hasIdentity: true, identification: .accepted,
                        authenticationFailed: false, subscribed: stage == .streaming,
                        authenticated: stage == .streaming || stage == .waitingSubscription)
    }

    func testNoSessionIsIdleUntilTheUserAsksForALocation() {
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: false, unavailable: nil, snapshots: []), .idle)
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: true, unavailable: nil, snapshots: []), .idle)
    }

    func testAnUnavailableEndpointWinsOverEveryOtherState() {
        let state = AccessoryStateResolver.resolve(desired: true,
                                                   unavailable: "CoreAccessories 不可用",
                                                   snapshots: [snapshot(stage: .streaming)])
        XCTAssertEqual(state, .unavailable("CoreAccessories 不可用"))
    }

    func testStagesMapToConnectingReadyAndFailed() {
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: true, unavailable: nil,
                                                      snapshots: [snapshot(stage: .link)]),
                       .connecting(.link))
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: true, unavailable: nil,
                                                      snapshots: [snapshot(stage: .identifying)]),
                       .connecting(.identifying))
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: true, unavailable: nil,
                                                      snapshots: [snapshot(stage: .authenticating)]),
                       .connecting(.authenticating))
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: true, unavailable: nil,
                                                      snapshots: [snapshot(stage: .waitingSubscription)]),
                       .ready)
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: true, unavailable: nil,
                                                      snapshots: [snapshot(stage: .streaming)]),
                       .ready)
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: true, unavailable: nil,
                                                      snapshots: [snapshot(stage: .failed, error: "链路中断")]),
                       .failed("链路中断"))
    }

    func testAFailureWithoutAMessageStillCarriesSomeReason() {
        let state = AccessoryStateResolver.resolve(desired: true, unavailable: nil,
                                                   snapshots: [snapshot(stage: .failed)])
        guard case let .failed(message) = state else {
            return XCTFail("expected failed, got \(state)")
        }
        XCTAssertFalse(message.isEmpty)
    }

    func testStoppedSessionIsIdleWhenTheUserStoppedIt() {
        XCTAssertEqual(AccessoryStateResolver.resolve(desired: false, unavailable: nil,
                                                      snapshots: [snapshot(stage: .stopped)]),
                       .idle)
    }

    func testAuthenticationAndIdentificationRejectionAreFailures() {
        var rejected = snapshot(stage: .authenticating)
        rejected.authenticationFailed = true
        guard case .failed = AccessoryStateResolver.resolve(desired: true, unavailable: nil, snapshots: [rejected]) else {
            return XCTFail("authentication rejection must not stay connecting")
        }
        rejected.authenticationFailed = false
        rejected.identification = .rejected
        guard case .failed = AccessoryStateResolver.resolve(desired: true, unavailable: nil, snapshots: [rejected]) else {
            return XCTFail("identification rejection must not stay connecting")
        }
    }
}
