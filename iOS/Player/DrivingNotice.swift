import SwiftUI

/// The safety warning about using Player in a car. It has to be accepted once: on the iPhone, when Player opens,
/// so that nobody has to read it on the road. Without that, the car screen asks for it (`CarPlaySceneDelegate`).
@MainActor
final class DrivingNotice: ObservableObject {
    static let shared = DrivingNotice()

    /// To be raised when the text changes in substance: it is then asked again.
    private static let version = 1
    private static let key = "driving-notice-accepted"

    @Published private(set) var accepted = UserDefaults.standard.integer(forKey: key) >= version
    /// While the car screen is on, the iPhone never asks for anything.
    @Published var inCar = false

    /// CarPlay only exists on the iPhone.
    var isNeeded: Bool { !accepted && !inCar && UIDevice.current.userInterfaceIdiom == .phone }

    func accept() {
        UserDefaults.standard.set(Self.version, forKey: Self.key)
        accepted = true
    }

    /// On the car screen, read at a glance. Small screens take the shorter one.
    static let short = [
        "Avertissement de sécurité. Utiliser un écran en conduisant peut provoquer un accident grave. Choisis ton écoute à l'arrêt et respecte le code de la route. Le conducteur est seul responsable de sa conduite.",
        "Utiliser un écran en conduisant peut provoquer un accident grave. Choisis ton écoute à l'arrêt."
    ]
}

/// The full text, also found in Settings.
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

/// Shown instead of the app until it is accepted: no other screen can open above it.
struct DrivingNoticeView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "car.fill").font(.largeTitle).foregroundStyle(.red).accessibilityHidden(true)
                Text("Avertissement de sécurité").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                DrivingNoticeText()
                Link("Lire les conditions d'utilisation", destination: Links.drivingTerms)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            Button { DrivingNotice.shared.accept() } label: {
                Text("J'ai compris et j'accepte").fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(24)
            .background(Color(.systemBackground))
        }
        .background(Color(.systemBackground).ignoresSafeArea())
    }
}
