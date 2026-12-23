import XCTest
@testable import Player

/// The dial of the App Store builds' Pocket theme: a turn counts notches, whatever the starting point.
final class PocketDialTests: XCTestCase {
    private func point(_ degrees: Double, _ distance: Double = 0.8) -> CGPoint {
        CGPoint(x: distance * cos(degrees * .pi / 180), y: distance * sin(degrees * .pi / 180))
    }

    func testFirstTouchDoesNotTurn() {
        var turn = PocketDial.Turn()
        XCTAssertEqual(turn.move(to: point(90)), 0)
        XCTAssertEqual(turn.angle, 0)
    }

    func testNotchesInBothDirections() {
        var turn = PocketDial.Turn()
        _ = turn.move(to: point(0))
        XCTAssertEqual(turn.move(to: point(32)), 2)
        XCTAssertEqual(turn.move(to: point(-1)), -2)
    }

    func testSmallMovesAddUp() {
        var turn = PocketDial.Turn()
        let notches = stride(from: 0.0, through: 361, by: 1).reduce(0) { $0 + turn.move(to: point($1)) }
        XCTAssertEqual(notches, 24)
    }

    func testCrossesTheLeftSideWithoutAJump() {
        var turn = PocketDial.Turn()
        _ = turn.move(to: point(170))
        XCTAssertEqual(turn.move(to: point(-170)), 1)
        XCTAssertEqual(turn.angle, 20 * .pi / 180, accuracy: 1e-9)
    }

    func testCenterAndNewTouchStartAgain() {
        var turn = PocketDial.Turn()
        _ = turn.move(to: point(0))
        XCTAssertEqual(turn.move(to: point(180, 0.05)), 0, "too close to the center")
        XCTAssertEqual(turn.move(to: point(180)), 0)
        turn.end()
        XCTAssertEqual(turn.move(to: point(90)), 0, "new touch")
    }
}
