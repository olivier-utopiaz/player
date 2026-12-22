import SwiftUI

/// Keeps one window on screen among the main window, the full player and the mini player (issue #60).
@MainActor
final class WindowSwitcher {
    static let shared = WindowSwitcher()

    static let main = "main"
    static let ids = [main, "player", "mini"]

    /// The window opened last, until it closes.
    private(set) var current: String?

    /// The full player or the mini player is the window to keep.
    var playerIsOpen: Bool { current != nil && current != Self.main }

    /// A window has just opened: the ones to close. While the main window is busy (a form or the
    /// welcome screens), it shares the screen with the player: nothing being typed is lost, and
    /// the player is still there once the form is done.
    func opened(_ id: String, mainIsBusy: Bool) -> [String] {
        if id == Self.main, mainIsBusy, playerIsOpen { return [] }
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
    private var formAsked: Bool { ui.sheet != nil || !settings.onboarded }
    /// Also counts the sheets a view opens by itself (cover chooser, delete confirmation…).
    private var mainIsBusy: Bool {
        formAsked || NSApp.windows.contains {
            $0.identifier?.rawValue.hasPrefix(WindowSwitcher.main) == true && $0.attachedSheet != nil
        }
    }

    func body(content: Content) -> some View {
        content
            .background(WindowProbe(visibilityChanged: visibilityChanged, sheetEnded: sheetEnded))
            // A form asked for from a player (morning album, alarm…) needs the main window.
            .onChange(of: formAsked) { _, asked in
                if asked, id != WindowSwitcher.main { openWindow(id: WindowSwitcher.main) }
            }
    }

    private func visibilityChanged(_ visible: Bool) {
        guard visible else {
            if WindowSwitcher.shared.closed(id) { openWindow(id: WindowSwitcher.main) }
            return
        }
        for other in WindowSwitcher.shared.opened(id, mainIsBusy: mainIsBusy) { dismissWindow(id: other) }
        // At launch, the full player comes back after the main window, which would close it otherwise.
        if ui.reopenPlayerWindow, id != "mini" {
            ui.reopenPlayerWindow = false
            if id == WindowSwitcher.main { openWindow(id: "player") }
        }
    }

    /// The main window stayed for a form while a player was open: it can close now.
    private func sheetEnded() {
        guard id == WindowSwitcher.main, !mainIsBusy, WindowSwitcher.shared.playerIsOpen else { return }
        dismissWindow(id: WindowSwitcher.main)
    }
}

/// Tells when the window that contains the view really opens or closes, and when a sheet leaves it.
/// onAppear and onDisappear can't: SwiftUI loads the content of every window at launch, shown or
/// not, and keeps it afterwards.
private struct WindowProbe: NSViewRepresentable {
    var visibilityChanged: (Bool) -> Void
    var sheetEnded: () -> Void

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) {
        v.visibilityChanged = visibilityChanged
        v.sheetEnded = sheetEnded
    }

    final class Probe: NSView {
        var visibilityChanged: ((Bool) -> Void)?
        var sheetEnded: (() -> Void)?
        private var visible = false
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            observation = window?.observe(\.isVisible, options: .initial) { [weak self] _, _ in
                DispatchQueue.main.async { self?.check() }
            }
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(sheetDidEnd),
                                                   name: NSWindow.didEndSheetNotification, object: window)
        }

        @objc private func sheetDidEnd() {
            DispatchQueue.main.async { [weak self] in self?.sheetEnded?() }
        }

        private func check() {
            // Hiding the app closes nothing.
            guard let window, window.isVisible != visible, window.isVisible || !NSApp.isHidden else { return }
            visible = window.isVisible
            // Neither does the Dock, but coming back from it counts as opening.
            if !visible, window.isMiniaturized { return }
            visibilityChanged?(visible)
        }
    }
}
