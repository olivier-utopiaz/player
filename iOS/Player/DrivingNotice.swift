import SwiftUI

/// The safety warning about using Player in a car. It is only asked for in a car: the first time the car screen opens,
/// and nothing can be chosen there before it is accepted (`CarPlaySceneDelegate`). The iPhone never shows it by itself.
@MainActor
enum DrivingNotice {
    /// To be raised when the text changes in substance: it is then asked again.
    private static let version = 1
    private static let key = "driving-notice-accepted"

    static var accepted: Bool { UserDefaults.standard.integer(forKey: key) >= version }
    static func accept() { UserDefaults.standard.set(version, forKey: key) }

    /// On the car screen, read at a glance. Small screens take the shorter one.
    static let short = [
        "Avertissement de sécurité. Utiliser un écran en conduisant peut provoquer un accident grave. Choisis ton écoute à l'arrêt et respecte le code de la route. Le conducteur est seul responsable de sa conduite.",
        "Utiliser un écran en conduisant peut provoquer un accident grave. Choisis ton écoute à l'arrêt."
    ]
}

/// The full text, in Settings.
struct DrivingNoticeText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Utiliser un écran en conduisant peut provoquer un accident grave.").font(.headline)
            point("Choisis ton écoute à l'arrêt, avant de prendre la route.")
            point("Ne cherche jamais une radio, un podcast ou un album en conduisant.")
            point("Ne manipule pas ton iPhone au volant.")
            point("Respecte le code de la route en toutes circonstances.")
            Text("Le conducteur est seul responsable de sa conduite et de l'usage de Player au volant.").fontWeight(.semibold)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func point(_ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: { Image(systemName: "exclamationmark.circle").foregroundStyle(.red) }
    }
}
