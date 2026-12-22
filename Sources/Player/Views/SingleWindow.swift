import SwiftUI

/// Keeps one window on screen among the main window, the full player and the mini player (issue #60).
@MainActor
final class WindowSwitcher {
    static let shared = WindowSwitcher()

    static let main = "main"
    static let ids = [main, "player", "mini"]

    /// The window opened last, until it closes.
    private(set) var current: String?

    /// The full player or the mini player was opened last.
    var playerIsOpen: Bool { current != nil && current != Self.main }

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
            .background(WindowVisibility { visible in
                if visible {
                    for other in WindowSwitcher.shared.opened(id, mainIsBusy: mainIsBusy) { dismissWindow(id: other) }
                } else if WindowSwitcher.shared.closed(id) {
                    openWindow(id: WindowSwitcher.main)
                }
            })
            .onChange(of: mainIsBusy) { _, busy in
                if busy {
                    // A form asked for from a player (morning album, alarm…) needs the main window.
                    if id != WindowSwitcher.main { openWindow(id: WindowSwitcher.main) }
                } else if id == WindowSwitcher.main, WindowSwitcher.shared.playerIsOpen {
                    // A player was opened while the form was up: the main window can close now.
                    dismissWindow(id: WindowSwitcher.main)
                }
            }
    }
}

/// Tells when the window that contains the view really opens or closes. onAppear and onDisappear
/// can't: SwiftUI loads the content of every window at launch, shown or not, and keeps it afterwards.
private struct WindowVisibility: NSViewRepresentable {
    var changed: (Bool) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.changed = changed }

    final class Probe: NSView {
        var changed: ((Bool) -> Void)?
        private var visible = false
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = window?.observe(\.isVisible, options: .initial) { [weak self] _, _ in
                DispatchQueue.main.async { self?.check() }
            }
        }

        private func check() {
            // A window in the Dock, or a hidden app: not closed.
            guard let window, window.isVisible != visible,
                  window.isVisible || !(window.isMiniaturized || NSApp.isHidden) else { return }
            visible = window.isVisible
            changed?(visible)
        }
    }
}
