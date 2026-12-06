import SwiftUI

/// Choix de la langue de Player (Réglages › Général).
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

    /// Ferme Player et le rouvre une seconde plus tard.
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}
