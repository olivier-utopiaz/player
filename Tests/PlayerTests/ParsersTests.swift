// Formats shared with the Flutter version: RSS feeds, OPML, XSPF and M3U playlists.

import XCTest
@testable import Player

final class ParsersTests: XCTestCase {
    private let feed = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:psc="http://podlove.org/simple-chapters">
      <channel>
        <title>Test Show</title>
        <itunes:author>Test Author</itunes:author>
        <itunes:image href="https://example.com/show.jpg"/>
        <item>
          <title>Episode 2</title>
          <enclosure url="https://example.com/ep2.mp3" type="audio/mpeg" length="1"/>
          <pubDate>Tue, 03 Dec 2026 06:00:00 +0100</pubDate>
          <itunes:duration>1:02:03</itunes:duration>
          <description>&lt;p&gt;Hello&amp;nbsp;&lt;b&gt;world&lt;/b&gt;&lt;/p&gt;</description>
        </item>
        <item>
          <title>No audio, skipped</title>
        </item>
        <item>
          <title>Episode 1</title>
          <enclosure url="https://example.com/ep1.mp3" type="audio/mpeg" length="1"/>
          <itunes:duration>754</itunes:duration>
          <psc:chapters version="1.2">
            <psc:chapter start="00:00:00" title="Intro"/>
            <psc:chapter start="00:05:30" title="Main topic"/>
          </psc:chapters>
        </item>
      </channel>
    </rss>
    """

    func testRSSReadsTheShowTitleAuthorAndArtwork() {
        let p = RSSParser.parse(Data(feed.utf8), podcastTitle: "")
        XCTAssertEqual(p.title, "Test Show")
        XCTAssertEqual(p.author, "Test Author")
        XCTAssertEqual(p.artwork, "https://example.com/show.jpg")
    }

    func testRSSSkipsItemsWithoutAudio() {
        let p = RSSParser.parse(Data(feed.utf8), podcastTitle: "")
        XCTAssertEqual(p.episodes.map(\.title), ["Episode 2", "Episode 1"])
    }

    func testRSSReadsDurationsAsHMSAndAsSeconds() {
        let p = RSSParser.parse(Data(feed.utf8), podcastTitle: "")
        XCTAssertEqual(p.episodes.map(\.duration), [3723, 754])
    }

    func testRSSReadsDatesWithATimeZoneOffset() {
        let p = RSSParser.parse(Data(feed.utf8), podcastTitle: "")
        XCTAssertEqual(p.episodes[0].date, Date(timeIntervalSince1970: 1_796_274_000)) // 2026-12-03 05:00 UTC
    }

    func testRSSTurnsTheHTMLDescriptionIntoPlainText() {
        let p = RSSParser.parse(Data(feed.utf8), podcastTitle: "")
        XCTAssertEqual(p.episodes[0].summary, "Hello world")
    }

    func testRSSReadsPodloveChapters() {
        let p = RSSParser.parse(Data(feed.utf8), podcastTitle: "")
        XCTAssertEqual(p.episodes[1].chapters?.map(\.title), ["Intro", "Main topic"])
        XCTAssertEqual(p.episodes[1].chapters?.last?.start, 330)
    }

    func testOPMLReadsEveryOutlineWithAFeed() {
        let opml = """
        <opml version="2.0"><body><outline text="Tech">
          <outline type="rss" text="Show A" xmlUrl="https://a.example/feed"/>
          <outline type="rss" title="Show B" xmlUrl="https://b.example/feed"/>
        </outline></body></opml>
        """
        let list = OPMLParser.parse(Data(opml.utf8))
        XCTAssertEqual(list.map(\.title), ["Show A", "Show B"])
        XCTAssertEqual(list.map(\.feedURL), ["https://a.example/feed", "https://b.example/feed"])
    }

    func testXSPFSplitsTheAnnotationIntoGroupAndStyle() {
        let xspf = """
        <playlist xmlns="http://xspf.org/ns/0/" version="1"><trackList>
          <track><location>https://fip.example/live</location><title>FIP</title><annotation>France · Eclectic</annotation></track>
        </trackList></playlist>
        """
        let s = XSPFParser.parse(Data(xspf.utf8))
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s.first?.group, "France")
        XCTAssertEqual(s.first?.style, "Eclectic")
    }

    func testM3UReadsTitleLogoAndGroup() {
        let m3u = "#EXTM3U\n#EXTINF:-1 tvg-logo=\"https://l.example/logo.png\" group-title=\"Jazz / Bebop\",Jazz Radio\nhttps://j.example/live\n"
        let s = M3UParser.parse(m3u)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s.first?.title, "Jazz Radio")
        XCTAssertEqual(s.first?.image, "https://l.example/logo.png")
        XCTAssertEqual(s.first?.group, "Jazz")
        XCTAssertEqual(s.first?.style, "Bebop")
    }

    func testCleanTitleRemovesTheTechnicalMention() {
        let s = Station(title: "FIP Jazz (AAC 192k)", url: "x", group: "Radios", style: "", image: "")
        XCTAssertEqual(s.cleanTitle, "FIP Jazz")
    }
}
