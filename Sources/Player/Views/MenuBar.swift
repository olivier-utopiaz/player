import SwiftUI
import Combine

/// Icône de la barre des menus, avec ce qui joue en texte défilant.
struct MenuBarLabel: View {
    @EnvironmentObject private var engine: AudioEngine
    @ViewState private var offset = 0
    private let width = 26
    private let timer = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "radio")
            if !text.isEmpty { Text(window) }
        }
        .onReceive(timer) { _ in if text.count > width { offset += 1 } }
        .onChange(of: text) { _, _ in offset = 0 }
    }

    private var text: String {
        guard engine.isPlaying, let c = engine.current else { return "" }
        if let t = engine.track { return "\(t.artist) · \(t.title)" }
        if c.kind == .radio { return c.title }
        return "\(c.subtitle.components(separatedBy: " · ").first ?? "") · \(c.title)"
    }

    private var window: String {
        guard text.count > width else { return text }
        let loop = Array(text + "      ")
        return String((0..<width).map { loop[(offset + $0) % loop.count] })
    }
}

/// Menu de l'icône.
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
        Button("Réveil…") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true); UIStateBridge.openAlarm() }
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
