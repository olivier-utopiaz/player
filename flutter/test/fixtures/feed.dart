// Podcast feed used by feeds_test.dart: two episodes with audio, one item without (to be skipped),
// dates with a time zone, durations in both formats, HTML description and chapters.

const feedXml = r'''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"
     xmlns:podcast="https://podcastindex.org/namespace/1.0" xmlns:psc="http://podlove.org/simple-chapters">
  <channel>
    <title>Test Show</title>
    <itunes:author>Test Author</itunes:author>
    <itunes:image href="https://example.com/show.jpg"/>
    <itunes:category text="Technology"/>
    <item>
      <title>Episode 2</title>
      <enclosure url="https://example.com/ep2.mp3" type="audio/mpeg" length="1"/>
      <pubDate>Thu, 03 Dec 2026 06:00:00 +0100</pubDate>
      <itunes:duration>1:02:03</itunes:duration>
      <description>&lt;p&gt;Hello&amp;nbsp;&lt;b&gt;world&lt;/b&gt;&lt;/p&gt;</description>
      <itunes:image href="https://example.com/ep2.jpg"/>
      <podcast:chapters url="https://example.com/ep2-chapters.json" type="application/json+chapters"/>
    </item>
    <item>
      <title>No audio, skipped</title>
      <description>This item has no enclosure.</description>
    </item>
    <item>
      <title>Episode 1</title>
      <enclosure url="https://example.com/ep1.mp3" type="audio/mpeg" length="1"/>
      <pubDate>Wed, 02 Dec 2026 18:30:00 GMT</pubDate>
      <itunes:duration>754</itunes:duration>
      <psc:chapters version="1.2">
        <psc:chapter start="00:00:00" title="Intro"/>
        <psc:chapter start="00:05:30.500" title="Main topic" href="https://example.com/topic"/>
      </psc:chapters>
    </item>
  </channel>
</rss>
''';
