// Podcast progress on Mac: where an episode was left, and when it counts as played.
// Runs with `swift test` (or `./build.sh test`); the app itself is not changed.

import XCTest
@testable import Player

final class EpisodeProgressTests: XCTestCase {
    private let key = "episodeProgress"
    private var saved: Any?

    // The tests run in the xctest process, whose preferences are not the app's; the value is still
    // put back afterwards so that running the tests leaves nothing behind.
    override func setUp() {
        super.setUp()
        saved = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
    }

    override func tearDown() {
        if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        super.tearDown()
    }

    func testEpisodeNeverPlayedHasNoPosition() {
        XCTAssertNil(EpisodeProgress.position(for: "new"))
        XCTAssertFalse(EpisodeProgress.isPlayed("new"))
    }

    func testSaveRemembersThePositionToResumeFrom() {
        EpisodeProgress.save(725, duration: 3600, for: "resume")
        XCTAssertEqual(EpisodeProgress.position(for: "resume"), 725)
        XCTAssertEqual(EpisodeProgress.duration(for: "resume"), 3600)
    }

    func testFractionIsPositionOverDuration() {
        EpisodeProgress.save(900, duration: 3600, for: "quarter")
        XCTAssertEqual(EpisodeProgress.fraction(for: "quarter"), 0.25)
    }

    func testMarkPlayedMarksTheEpisodeAsPlayed() {
        EpisodeProgress.save(100, duration: 3600, for: "done")
        EpisodeProgress.markPlayed("done")
        XCTAssertTrue(EpisodeProgress.isPlayed("done"))
        XCTAssertNil(EpisodeProgress.fraction(for: "done"))
    }

    func testProgressIsKeptInThePreferences() {
        EpisodeProgress.save(42, duration: 600, for: "https://example.com/kept.mp3")
        let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]]
        XCTAssertEqual(stored?["https://example.com/kept.mp3"], [42, 600])
    }
}
