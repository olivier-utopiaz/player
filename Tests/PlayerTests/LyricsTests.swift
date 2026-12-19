// Automatic lyrics search: what is asked to LRCLIB, what is kept, and what happens when the panel closes.

import XCTest
@testable import Player

final class LyricsTests: XCTestCase {
    private func queries(_ title: String, _ artist: String, _ album: String, hasDuration: Bool = true) -> [LyricsFinder.Query] {
        LyricsFinder.queries(title: title, artist: artist, album: album, hasDuration: hasDuration)
    }

    private func query(_ artist: String, _ album: String, _ title: String, guess: Bool = false) -> LyricsFinder.Query {
        LyricsFinder.Query(artist: artist, album: album, title: title, isGuess: guess)
    }

    func testNamesAreAskedAsTheyAreFirst() {
        XCTAssertEqual(queries("Song", "Artist", "Album").first, query("Artist", "Album", "Song"))
    }

    func testKnownArtistIsRemovedFromTheTitle() {
        XCTAssertEqual(queries("artist - Song", "Artist", "Album", hasDuration: false), [query("Artist", "Album", "Song")])
    }

    func testArtistIsReadFromTheAlbumFolder() {
        XCTAssertTrue(queries("Song", "", "Artist - Album").contains(query("Artist", "Album", "Song", guess: true)))
        XCTAssertTrue(queries("Artist - Song", "Music", "Artist - Album").contains(query("Artist", "Album", "Song", guess: true)))
    }

    func testYearIsNotAnArtist() {
        XCTAssertFalse(queries("Song", "Artist", "1994 - Album").contains { $0.artist == "1994" })
    }

    func testArtistIsReadFromTheTitleOfACompilation() {
        XCTAssertTrue(queries("Artist - Song", "Electro", "Best of").contains(query("Artist", "Best of", "Song", guess: true)))
    }

    func testTitleWithAVersionIsNotAnArtist() {
        XCTAssertFalse(queries("Song - Live", "Artist", "Album").contains { $0.artist == "Song" })
        XCTAssertEqual(queries("Artist - 2014 Remaster", "Artist", "Album").first, query("Artist", "Album", "Artist - 2014 Remaster"))
    }

    func testVersionWordInsideATitleIsNotAVersion() {
        XCTAssertTrue(queries("Oasis - Live Forever", "Rock", "Best of").contains(query("Oasis", "Best of", "Live Forever", guess: true)))
    }

    func testAlbumInAGenreFolderIsAskedWithoutTheArtist() {
        XCTAssertTrue(queries("Song", "Electro", "Album").contains(query("", "Album", "Song", guess: true)))
    }

    func testNoGuessWithoutTheDuration() {
        XCTAssertEqual(queries("Other - Song", "Electro", "Artist - Album", hasDuration: false),
                       [query("Electro", "Artist - Album", "Other - Song")])
    }

    func testAccentsInTwoPiecesAreJoined() {
        // Swift's == ignores this difference: we compare the bytes.
        XCTAssertEqual(Array(LyricsFinder.clean("pe\u{302}cheur").utf8), Array("p\u{EA}cheur".utf8))
    }

    func testNothingFoundIsKeptAWeekUnlessRetried() {
        let now = Date()
        func nothing(daysAgo: Double, search: Int?) -> LRCLib.Cached {
            LRCLib.Cached(synced: nil, plain: nil, instrumental: false, date: now.addingTimeInterval(-daysAgo * 86400), search: search)
        }
        XCTAssertTrue(nothing(daysAgo: 1, search: LRCLib.searchVersion).isUsable(retry: false, now: now))
        XCTAssertFalse(nothing(daysAgo: 1, search: LRCLib.searchVersion).isUsable(retry: true, now: now))
        XCTAssertFalse(nothing(daysAgo: 8, search: LRCLib.searchVersion).isUsable(retry: false, now: now))
        XCTAssertFalse(nothing(daysAgo: 1, search: nil).isUsable(retry: false, now: now))
        let found = LRCLib.Cached(synced: "[00:01.00] La", plain: nil, instrumental: false, date: .distantPast, search: nil)
        XCTAssertTrue(found.isUsable(retry: true, now: now))
    }

    @MainActor
    func testClosingThePanelDoesNotLoseTheSearch() async {
        let lyrics = Lyrics(lines: [LyricLine(id: 0, time: 1, text: "La")], source: .lrclib)
        let model = LyricsModel { _, _, _ in
            // Like a network request: a cancelled search finds nothing.
            do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return nil }
            return lyrics
        }
        let item = MediaItem(id: "t", kind: .track, title: "Song", subtitle: "Artist · Album", streamURL: "", duration: 100)
        let panel = Task { await model.load(item, retry: false) { 100 } }
        try? await Task.sleep(nanoseconds: 50_000_000)
        panel.cancel()
        await panel.value
        XCTAssertEqual(model.state, .loaded(lyrics))
    }

    @MainActor
    func testAnotherTrackStopsTheSearch() async {
        let model = LyricsModel { item, _, _ in
            if item.id == "a" { try? await Task.sleep(nanoseconds: 200_000_000) }
            return Lyrics(lines: [LyricLine(id: 0, time: 1, text: Task.isCancelled ? "cancelled" : item.id)], source: .lrclib)
        }
        func item(_ id: String) -> MediaItem {
            MediaItem(id: id, kind: .track, title: id, subtitle: "Artist · Album", streamURL: "", duration: 100)
        }
        let first = Task { await model.load(item("a"), retry: false) { 100 } }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await model.load(item("b"), retry: false) { 100 }
        await first.value
        guard case .loaded(let l) = model.state else { return XCTFail("no lyrics") }
        XCTAssertEqual(l.plainText, "b")
    }
}
