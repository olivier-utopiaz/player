import XCTest
@testable import Player

/// The Pocket theme's scroll wheel: a press acts on the part under the finger, a turn changes the volume.
final class PocketWheelTests: XCTestCase {
    func testPressMapsToThePartUnderTheFinger() {
        XCTAssertEqual(PocketWheel.zone(at: .zero), .center)
        XCTAssertEqual(PocketWheel.zone(at: CGPoint(x: 0, y: -0.8)), .top)
        XCTAssertEqual(PocketWheel.zone(at: CGPoint(x: 0.8, y: 0)), .right)
        XCTAssertEqual(PocketWheel.zone(at: CGPoint(x: 0, y: 0.8)), .bottom)
        XCTAssertEqual(PocketWheel.zone(at: CGPoint(x: -0.8, y: 0)), .left)
        XCTAssertEqual(PocketWheel.zone(at: CGPoint(x: 0.9, y: 0.9)), .none, "outside the wheel")
    }

    func testAFullTurnChangesTheVolumeBy100Percent() {
        XCTAssertEqual(PocketWheel.volumeDelta(2 * .pi), 1, accuracy: 1e-9)
        XCTAssertEqual(PocketWheel.volumeDelta(-.pi / 2), -0.25, accuracy: 1e-9)
    }

    func testEveryThemeHasANameAndATagline() {
        for skin in PlayerSkin.allCases {
            XCTAssertFalse(skin.name.isEmpty, skin.rawValue)
            XCTAssertFalse(skin.tagline.isEmpty, skin.rawValue)
        }
    }
}
