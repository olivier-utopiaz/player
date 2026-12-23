// Order of the radio groups on screen: the user's own additions first.

import XCTest
@testable import Player

final class StationGroupsTests: XCTestCase {
    func testOwnAdditionsComeFirstAndTheOthersKeepTheirOrder() {
        XCTAssertEqual(StationStore.ownGroupFirst(["FIP", "Jazz", "Mes ajouts", "Angleterre"]),
                       ["Mes ajouts", "FIP", "Jazz", "Angleterre"])
    }

    func testOrderIsUnchangedWithoutOwnAdditions() {
        XCTAssertEqual(StationStore.ownGroupFirst(["FIP", "Jazz"]), ["FIP", "Jazz"])
        XCTAssertEqual(StationStore.ownGroupFirst([]), [])
    }
}
