// Listing of the music folders: tracks handed over folder by folder, and what leaves the library after a scan.
// Runs with `swift test` (or `./build.sh test`), in a temporary folder.

import XCTest
@testable import Player

final class LocalScannerTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("player-scan-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // /var is a link to /private/var: the enumerator gives back the real path.
        root = try XCTUnwrap(dir.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: root)
    }

    private func add(_ path: String) throws {
        let url = URL(fileURLWithPath: root).appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0]).write(to: url)
    }

    private func track(_ path: String) -> LocalTrack {
        LocalTrack(path: path, title: "", artist: "", album: "", albumArtist: "", modified: 0)
    }

    func testTracksArriveFolderByFolder() async throws {
        try add("Artist/One/01.mp3")
        try add("Artist/One/02.flac")
        try add("Artist/One/cover.jpg")
        try add("Artist/Two/01.m4a")
        try add("Artist/Two/.hidden.mp3")
        var folders: [[String]] = []
        var ends: [[String]] = []
        for await step in LocalScanner.steps(in: [root]) {
            switch step {
            case .files(_, let files): folders.append(files.map { String($0.path.dropFirst(root.count + 1)) }.sorted())
            case .end(_, let unread): ends.append(unread)
            }
        }
        XCTAssertEqual(folders.sorted { $0[0] < $1[0] }, [["Artist/One/01.mp3", "Artist/One/02.flac"], ["Artist/Two/01.m4a"]])
        XCTAssertEqual(ends, [[]])
    }

    func testMissingFolderIsReportedAsUnread() async {
        var unread = Set<String>()
        for await step in LocalScanner.steps(in: [root + "/gone"]) {
            if case .end(_, let failed) = step { unread.formUnion(failed) }
        }
        XCTAssertEqual(unread, [root + "/gone"])
    }

    func testOnlyListedFoldersLoseTheirMissingTracks() {
        let paths = ["/a/kept.mp3", "/a/deleted.mp3", "/a/locked/x.mp3", "/ab/other.mp3", "/b/offline.mp3"]
        let index = Dictionary(uniqueKeysWithValues: paths.map { ($0, track($0)) })
        let left = LocalScanner.pruned(index, seen: ["/a/kept.mp3"], listed: ["/a"], unread: ["/a/locked"])
        XCTAssertEqual(Set(left.keys), ["/a/kept.mp3", "/a/locked/x.mp3", "/ab/other.mp3", "/b/offline.mp3"])
    }

    func testRenamedFolderHidesItsFormerTracks() {
        var old = track("/a/Albm/01.mp3"), new = track("/a/Album/01.mp3"), other = track("/a/Albm/02.mp3")
        (old.title, old.track) = ("Song", 1)
        (new.title, new.track) = ("Song", 1)
        (other.title, other.track) = ("Other", 2)
        let left = LocalScanner.withoutFormerCopies([old, new, other], seen: [new.path])
        XCTAssertEqual(left.map(\.path), [new.path, other.path])
    }

    func testUnreachableFileIsLeftForTheNextScan() async {
        let tracks = await LocalScanner.read([.init(path: root + "/gone.mp3", modified: 0)])
        XCTAssertTrue(tracks.isEmpty)
    }
}
