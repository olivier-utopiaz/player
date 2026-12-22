import XCTest
@testable import Player

/// Tracks that leave the library with a removed music folder.
final class RemoveFolderTests: XCTestCase {
    private let tracks = ["/Music/a.mp3": 1, "/Music/Jazz/b.mp3": 2, "/Music 2/c.mp3": 3]

    func testRemovesOnlyTheTracksOfThatFolder() {
        // "Music 2" starts with "Music" but is another folder.
        XCTAssertEqual(LocalLibrary.without(["/Music"], keeping: ["/Music 2"], in: tracks), ["/Music 2/c.mp3": 3])
        XCTAssertEqual(LocalLibrary.without(["/Music/"], keeping: [], in: tracks), ["/Music 2/c.mp3": 3])
    }

    func testKeepsTheTracksOfASubfolderStillListed() {
        XCTAssertEqual(LocalLibrary.without(["/Music"], keeping: ["/Music/Jazz"], in: tracks),
                       ["/Music/Jazz/b.mp3": 2, "/Music 2/c.mp3": 3])
    }
}
