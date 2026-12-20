import SwiftUI

/// Choice of Player's language (Settings › General).
struct LanguagePicker: View {
    @State private var choice = AppLanguage.saved
    private let atLaunch = AppLanguage.saved

    var body: some View {
        Picker("Langue de Player", selection: $choice) {
            ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
        }
        .onChange(of: choice) { _, new in AppLanguage.save(new) }
        if choice != atLaunch {
            HStack {
                Text("La nouvelle langue s'applique au prochain lancement.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Relancer Player") { Self.relaunch() }
            }
        }
    }

    /// Quits Player and reopens it a second later.
    static func relaunch() {
        #if APP_STORE
        // The App Sandbox does not allow relaunching through a shell: Launch Services opens a new
        // copy of Player, then this one quits. The playback is stopped and the state saved first,
        // so the new copy reads it up to date and the two never play at the same time.
        AppDelegate.saveState(Hub.engine)
        Hub.engine?.pause()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { app, _ in
            // If the new copy could not start, this one stays open (the language applies at the next launch).
            guard app != nil else { return }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        #else
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
        #endif
    }
}
