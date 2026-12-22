import SwiftUI

/// Keeps one window on screen among the main window, the full player and the mini player (issue #60).
@MainActor
final class WindowSwitcher {
    static let shared = WindowSwitcher()

    static let main = "main"
    static let ids = [main, "player", "mini"]

    /// The window opened last, until it closes.
    private(set) var current: String?

    /// A window has just opened: the ones to close. The main window stays while it is busy
    /// (a form or the welcome screens), so that nothing being typed is lost.
    func opened(_ id: String, mainIsBusy: Bool) -> [String] {
        current = id
        return Self.ids.filter { $0 != id && !($0 == Self.main && mainIsBusy) }
    }

    /// A window has just closed: true when the main window must come back, because a player
    /// was closed without another window taking over.
    func closed(_ id: String) -> Bool {
        guard current == id else { return false }
        current = nil
        return id != Self.main
    }
}

/// Put on the content of each of these windows: applies the rule wherever the window is
/// opened or closed from (buttons, menus, shortcuts, menu bar, red button).
struct SingleWindow: ViewModifier {
    let id: String
    @ObservedObject var ui: UIState
    @ObservedObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    /// The main window shows the forms and the welcome screens.
    private var mainIsBusy: Bool { ui.sheet != nil || !settings.onboarded }

    func body(content: Content) -> some View {
        content
            .onAppear {
                for other in WindowSwitcher.shared.opened(id, mainIsBusy: mainIsBusy) { dismissWindow(id: other) }
            }
            .onDisappear {
                if WindowSwitcher.shared.closed(id) { openWindow(id: WindowSwitcher.main) }
            }
            // A form asked for from a player (morning album, alarm…) needs the main window.
            .onChange(of: mainIsBusy) { _, busy in
                if busy, id != WindowSwitcher.main { openWindow(id: WindowSwitcher.main) }
            }
    }
}
