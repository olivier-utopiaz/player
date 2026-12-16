// Which episode follows the one that just ended ("Play a podcast's episodes back to back").
// Runs with `swift test` (or `./build.sh test`); the app itself is not changed.

import XCTest
@testable import Player

@MainActor
final class NextEpisodeTests: XCTestCase {
    private func episode(_ id: String, day: Int) -> Episode {
        Episode(title: id, audioURL: id, date: Date(timeIntervalSince1970: Double(day) * 86_400),
                duration: nil, summary: "", artwork: nil, podcastTitle: "Show")
    }

    /// Feed order on purpose not sorted: the dates decide.
    private func show(serial: Bool) -> Podcast {
        Podcast(title: "Show", feedURL: "feed", serial: serial,
                episodes: [episode("e2", day: 2), episode("e4", day: 4), episode("e1", day: 1), episode("e3", day: 3)])
    }

    private func next(_ id: String, serial: Bool = false, played: Set<String> = []) -> String? {
        PodcastStore.nextEpisode(after: id, in: [show(serial: serial)], isPlayed: { played.contains($0) })?.id
    }

    func testEpisodicShowGoesToTheOlderEpisode() {
        XCTAssertEqual(next("e4"), "e3")
    }

    func testPlayedEpisodesAreSkipped() {
        XCTAssertEqual(next("e4", played: ["e3"]), "e2")
    }

    func testAtTheOldestEpisodeNewerUnplayedOnesComeNext() {
        XCTAssertEqual(next("e1", played: ["e2"]), "e3")
    }

    func testSerialShowGoesToTheNewerEpisode() {
        XCTAssertEqual(next("e2", serial: true), "e3")
    }

    func testNothingLeftToPlay() {
        XCTAssertNil(next("e4", played: ["e1", "e2", "e3"]))
    }

    func testUnknownEpisode() {
        XCTAssertNil(next("other"))
    }
}
