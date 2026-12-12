// Scrolling title in the Mac menu bar (issue #28): fixed width, whole-point steps, seamless loop.

import XCTest
@testable import Player

@MainActor
final class MenuBarMarqueeTests: XCTestCase {
    private let long = "Un artiste au nom assez long · Un titre de morceau encore plus long que lui"

    func testShortTitleDoesNotScroll() {
        let marquee = MenuBarMarquee()
        marquee.show("FIP")
        XCTAssertFalse(marquee.scrolls)
        XCTAssertEqual(marquee.image(for: "FIP").size.width, marquee.image(for: "FIP").size.width.rounded(.up))
    }

    func testLongTitleScrollsByWholePoints() {
        let marquee = MenuBarMarquee()
        marquee.show(long)
        XCTAssertTrue(marquee.scrolls)
        for _ in 0..<37 { marquee.tick() }
        XCTAssertEqual(marquee.offset, 37)
        XCTAssertEqual(marquee.offset, marquee.offset.rounded(), "always on a whole point")
    }

    /// The contract behind the fix: the label's width must not depend on the offset, or the
    /// radio icon moves. (The smoothness itself is checked by eye in the menu bar.)
    func testImageWidthStaysTheSameWhileScrolling() {
        let marquee = MenuBarMarquee()
        marquee.show(long)
        let size = marquee.image(for: long).size
        XCTAssertLessThanOrEqual(size.width, MenuBarMarquee.maxWidth + 40)
        for _ in 0..<200 {
            marquee.tick()
            XCTAssertEqual(marquee.image(for: long).size, size)
        }
    }

    func testLoopsBackAfterTitleAndGap() {
        XCTAssertEqual(MenuBarMarquee.next(0, loop: 300), 1)
        XCTAssertEqual(MenuBarMarquee.next(298, loop: 300), 299)
        XCTAssertEqual(MenuBarMarquee.next(299, loop: 300), 0)
    }

    func testNewTitleStartsFromTheBeginning() {
        let marquee = MenuBarMarquee()
        marquee.show(long)
        for _ in 0..<10 { marquee.tick() }
        marquee.show(long + " (live)")
        XCTAssertEqual(marquee.offset, 0)
        marquee.show("")
        XCTAssertFalse(marquee.scrolls)
    }

    /// With nothing playing, the label is the icon alone, drawn the same way as when a title shows.
    func testIconAloneWhenNothingPlays() {
        let marquee = MenuBarMarquee()
        let iconOnly = marquee.image(for: "")
        let withTitle = marquee.image(for: "FIP")
        XCTAssertGreaterThan(iconOnly.size.width, 0)
        XCTAssertGreaterThan(withTitle.size.width, iconOnly.size.width)
        XCTAssertEqual(iconOnly.size.height, withTitle.size.height)
    }
}
