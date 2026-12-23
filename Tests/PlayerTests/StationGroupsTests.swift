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

    func testStationsFollowTheSameOrder() {
        let list = [("a", "FIP"), ("b", "Mes ajouts"), ("c", "Jazz"), ("d", "Mes ajouts")].map {
            Station(title: $0.0, url: "https://\($0.0).example/live", group: $0.1, style: "", image: "")
        }
        XCTAssertEqual(StationStore.ownStationsFirst(list).map(\.title), ["b", "d", "a", "c"])
    }
}
