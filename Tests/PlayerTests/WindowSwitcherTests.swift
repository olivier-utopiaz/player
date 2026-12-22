import XCTest
@testable import Player

/// One window at a time among the main window, the full player and the mini player.
@MainActor
final class WindowSwitcherTests: XCTestCase {
    func testOpeningAWindowClosesTheOthers() {
        let s = WindowSwitcher()
        XCTAssertEqual(s.opened("main", mainIsBusy: false), ["player", "mini"])
        XCTAssertEqual(s.opened("player", mainIsBusy: false), ["main", "mini"])
        XCTAssertEqual(s.opened("mini", mainIsBusy: false), ["main", "player"])
    }

    func testMainWindowStaysWhileAFormIsOpen() {
        let s = WindowSwitcher()
        _ = s.opened("main", mainIsBusy: true)
        XCTAssertFalse(s.playerIsOpen)
        XCTAssertEqual(s.opened("player", mainIsBusy: true), ["mini"])
        XCTAssertTrue(s.playerIsOpen, "the main window closes once the form is done")
    }

    func testAFormAskedFromAPlayerDoesNotCloseIt() {
        let s = WindowSwitcher()
        _ = s.opened("player", mainIsBusy: false)
        XCTAssertEqual(s.opened("main", mainIsBusy: true), [])
        XCTAssertTrue(s.playerIsOpen, "the main window closes once the form is done")
    }

    func testClosingAPlayerBringsTheMainWindowBack() {
        let s = WindowSwitcher()
        _ = s.opened("player", mainIsBusy: false)
        XCTAssertTrue(s.closed("player"))
    }

    func testSwitchingWindowsDoesNotBringTheMainWindowBack() {
        let s = WindowSwitcher()
        _ = s.opened("main", mainIsBusy: false)
        _ = s.opened("player", mainIsBusy: false)
        XCTAssertFalse(s.closed("main"))
        _ = s.opened("mini", mainIsBusy: false)
        XCTAssertFalse(s.closed("player"))
    }

    func testClosingTheMainWindowLeavesOnlyTheMenuBar() {
        let s = WindowSwitcher()
        _ = s.opened("main", mainIsBusy: false)
        XCTAssertFalse(s.closed("main"))
    }
}
