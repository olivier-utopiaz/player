// Favorite radio stations on Mac (AppSettings): adding, removing, order, renaming.

import XCTest
@testable import Player

@MainActor
final class FavoritesTests: XCTestCase {
    private var original: [String] = []
    private var stored: Any?

    private func station(_ name: String) -> Station {
        Station(title: name, url: "https://\(name).example/live", group: "Radios", style: "", image: "")
    }

    // AppSettings is shared by the whole process: each test starts with no favorites, and both the
    // list and the stored preference are put back as they were afterwards.
    override func setUp() async throws {
        try await super.setUp()
        original = AppSettings.shared.favorites
        stored = UserDefaults.standard.object(forKey: "favorites")
        AppSettings.shared.setFavorites([])
    }

    override func tearDown() async throws {
        AppSettings.shared.setFavorites(original)
        if let stored { UserDefaults.standard.set(stored, forKey: "favorites") } else { UserDefaults.standard.removeObject(forKey: "favorites") }
        try await super.tearDown()
    }

    func testToggleFavoriteAddsThenRemovesTheStation() {
        let a = station("a")
        AppSettings.shared.toggleFavorite(a)
        XCTAssertTrue(AppSettings.shared.isFavorite(a))
        AppSettings.shared.toggleFavorite(a)
        XCTAssertFalse(AppSettings.shared.isFavorite(a))
    }

    func testFavoritesKeepTheOrderInWhichTheyWereAdded() {
        for name in ["c", "a", "b"] { AppSettings.shared.toggleFavorite(station(name)) }
        XCTAssertEqual(AppSettings.shared.favorites, ["https://c.example/live", "https://a.example/live", "https://b.example/live"])
    }

    func testRenameFavoriteKeepsThePlaceInTheList() {
        for name in ["a", "b"] { AppSettings.shared.toggleFavorite(station(name)) }
        AppSettings.shared.renameFavorite(from: "https://a.example/live", to: "https://a.example/new")
        XCTAssertEqual(AppSettings.shared.favorites, ["https://a.example/new", "https://b.example/live"])
    }

    func testFavoritesAreSavedInThePreferences() {
        AppSettings.shared.toggleFavorite(station("saved"))
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "favorites"), ["https://saved.example/live"])
    }
}
