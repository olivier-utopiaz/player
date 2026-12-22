import SwiftUI
import Combine

/// Menu bar icon, with what is playing as scrolling text.
///
/// The icon and the title are drawn into one image whose width only depends on the
/// title, and the title slides by whole points (issue #28). The previous version
/// shifted the title one character at a time in a proportional font: the label
/// changed width at every step, so the radio icon jumped sideways and the text shook.
struct MenuBarLabel: View {
    @EnvironmentObject private var engine: AudioEngine
    @StateObject private var marquee = MenuBarMarquee()

    var body: some View {
        Image(nsImage: marquee.image(for: text))
            .accessibilityLabel(text.isEmpty ? "Player" : text)
            .onAppear { marquee.show(text) }
            .onChange(of: text) { _, new in marquee.show(new) }
    }

    private var text: String {
        guard engine.isPlaying, let c = engine.current else { return "" }
        if let t = engine.track { return "\(t.artist) · \(t.title)" }
        if c.kind == .radio { return c.title }
        return "\(c.subtitle.components(separatedBy: " · ").first ?? "") · \(c.title)"
    }
}

/// Scrolling state and drawing of the menu bar title.
@MainActor
final class MenuBarMarquee: ObservableObject {
    /// Widest the title gets before it scrolls, in points (about the 26 characters shown before).
    static let maxWidth: CGFloat = 160
    /// Blank space between the end of the title and its next pass, in points.
    static let gap: CGFloat = 32
    /// One point per tick, 20 ticks a second: smooth, always on whole points, and light
    /// enough to run all day.
    static let interval: TimeInterval = 1.0 / 20
    /// Space between the icon and the title, in points (the spacing of the previous HStack).
    static let spacing: CGFloat = 4

    private static let font = NSFont.menuBarFont(ofSize: 0)
    /// The radio icon, built once: the same drawing whether a title shows or not.
    private static let icon = NSImage(systemSymbolName: "radio", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: font.pointSize, weight: .regular))

    /// How far the title has slid to the left, in whole points.
    @Published private(set) var offset: CGFloat = 0
    private(set) var text = ""
    private var title = NSAttributedString()
    /// Width of the whole title, rounded up to a whole point.
    private(set) var titleWidth: CGFloat = 0
    private var timer: Timer?
    private var screensAsleep = false
    /// Kept for the life of the app, like the menu bar label that owns this object.
    private var observers: [NSObjectProtocol] = []

    var scrolls: Bool { titleWidth > Self.maxWidth }

    init() {
        // No point redrawing the menu bar while the screens are off.
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensAsleep = true; self?.restartTimer() }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensAsleep = false; self?.restartTimer() }
            },
        ]
    }

    /// Starts over with a new title.
    func show(_ text: String) {
        guard text != self.text else { return }
        self.text = text
        title = Self.attributed(text)
        titleWidth = ceil(title.size().width)
        offset = 0
        restartTimer()
    }

    /// The timer only runs while the title is too long to fit, the screens are on and
    /// Reduce Motion is off: otherwise nothing wakes up.
    private func restartTimer() {
        timer?.invalidate()
        timer = nil
        guard scrolls, !screensAsleep, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return t.invalidate() }
                self.tick()
            }
        }
        // .common: keeps scrolling while the menu is open.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        offset = Self.next(offset, loop: titleWidth + Self.gap)
    }

    /// Next offset: one point further, back to 0 once a full title and its gap have gone by
    /// (the second copy drawn after the gap is then exactly where the first one started).
    nonisolated static func next(_ offset: CGFloat, loop: CGFloat) -> CGFloat {
        let next = offset + 1
        return next >= loop ? 0 : next
    }

    private static func attributed(_ text: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: text, attributes: [.font: font, .paragraphStyle: style])
    }

    /// The icon followed by the visible part of the title, as one template image, so the
    /// menu bar tints it like any other icon. Its width only depends on the title, never
    /// on the offset. A title that `show` has not seen yet (first render) is drawn from
    /// its start.
    func image(for text: String) -> NSImage {
        let current = text == self.text
        let title = current ? self.title : Self.attributed(text)
        let titleWidth = current ? self.titleWidth : ceil(title.size().width)
        let offset = current ? self.offset : 0
        let moving = current && timer != nil
        let height = NSStatusBar.system.thickness
        let icon = Self.icon
        let iconSize = icon?.size ?? .zero
        let textX = ceil(iconSize.width) + Self.spacing
        let visible = text.isEmpty ? 0 : min(titleWidth, Self.maxWidth)
        let width = text.isEmpty ? ceil(iconSize.width) : textX + visible
        let loop = titleWidth + Self.gap
        let textHeight = ceil(title.size().height)
        let textY = ((height - textHeight) / 2).rounded()
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            icon?.draw(in: NSRect(x: 0, y: ((height - iconSize.height) / 2).rounded(),
                                  width: iconSize.width, height: iconSize.height))
            guard visible > 0 else { return true }
            NSRect(x: textX, y: 0, width: visible, height: height).clip()
            if moving {
                title.draw(at: NSPoint(x: textX - offset, y: textY))
                title.draw(at: NSPoint(x: textX - offset + loop, y: textY))
            } else {
                // Still (fits, Reduce Motion, screens off, first render): cut with an ellipsis.
                title.draw(in: NSRect(x: textX, y: textY, width: visible, height: textHeight))
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// Icon menu.
struct MenuBarContent: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if engine.current != nil {
            Text(NowLines.primary(engine))
            Text(NowLines.secondary(engine))
        } else {
            Text("Rien en lecture")
        }
        Divider()
        Button(engine.isPlaying ? (engine.isLive ? "Arrêter" : "Pause") : "Lecture") { engine.togglePlay() }
        Button("Suivant") { engine.next() }
        Button("Précédent") { engine.previous() }
        if let l = NowLines.links(engine) {
            Divider()
            if let u = l.0 { Link("Chercher dans Spotify", destination: u) }
            if let u = l.1 { Link("Chercher dans Apple Music", destination: u) }
        }
        Divider()
        Menu("Arrêt programmé") { SleepTimerMenuItems() }
        Button("Réveil…") {
            // From a player, the main window opens with the form and closes after it.
            if !WindowSwitcher.shared.playerIsOpen { openWindow(id: "main") }
            NSApp.activate(ignoringOtherApps: true)
            UIStateBridge.openAlarm()
        }
        Text(AlarmClock.shared.summary)
        Divider()
        Button("Mini lecteur") { openWindow(id: "mini"); NSApp.activate(ignoringOtherApps: true) }
        Button("Mode soirée") { openWindow(id: "party"); NSApp.activate(ignoringOtherApps: true) }
        Button("Afficher Player") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quitter Player") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
