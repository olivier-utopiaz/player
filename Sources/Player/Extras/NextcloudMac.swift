import AppKit
import NetFS
import SwiftUI

// Nextcloud on Mac: your Nextcloud is mounted as a disk (WebDAV), just as the Finder does.
// macOS asks for your password in its own window and stores it in the keychain: Player never sees it.
// The music folder is then added to the "Music server", and tracks are played directly from Nextcloud.

enum NextcloudMount {
    /// WebDAV address of a user's files.
    static func davURL(server: String, user: String) -> URL? {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || user.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/index.php") { s = String(s.dropLast(10)) }
        let u = user.trimmingCharacters(in: .whitespaces).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? user
        return URL(string: "\(s)/remote.php/dav/files/\(u)/")
    }

    /// Mounts the share and returns the folder where it appears (in /Volumes).
    static func mount(_ url: URL) async -> String? {
        await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            var request: AsyncRequestID?
            let open = NSMutableDictionary()
            open[kNAUIOptionKey] = kNAUIOptionAllowUI
            let options = NSMutableDictionary()
            let status = NetFSMountURLAsync(url as CFURL, nil, nil, nil, open, options, &request, DispatchQueue.main) { status, _, points in
                let first = (points as? [String])?.first
                cont.resume(returning: status == 0 ? first : nil)
            }
            if status != 0 { cont.resume(returning: nil) }
        }
    }
}

struct NextcloudMountView: View {
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var ui: UIState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("nextcloud-server") private var server = ""
    @AppStorage("nextcloud-user") private var user = ""
    @ViewState var working = false
    @ViewState var error: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Color(red: 0, green: 0.51, blue: 0.79), Color(red: 0.18, green: 0.75, blue: 0.95)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "cloud.fill").font(.system(size: 26)).foregroundStyle(.white)
                }
                .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Connecter Nextcloud").font(.title2.weight(.bold))
                    Text("Ta musique sur Nextcloud, lue directement, sans synchronisation.").foregroundStyle(.secondary)
                }
            }
            Form {
                TextField("Adresse du serveur", text: $server, prompt: Text("cloud.exemple.fr"))
                TextField("Identifiant", text: $user, prompt: Text("ton nom d'utilisateur Nextcloud"))
            }
            Text("macOS te demandera ensuite ton mot de passe dans sa propre fenêtre (un mot de passe d'application Nextcloud est conseillé) et pourra le garder dans le trousseau. Choisis ensuite ton dossier de musique.")
                .font(.footnote).foregroundStyle(.secondary)
            if let error { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout) }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    connect()
                } label: {
                    if working { ProgressView().controlSize(.small) } else { Text("Se connecter") }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(working || NextcloudMount.davURL(server: server, user: user) == nil)
            }
        }
        .padding(24)
        .frame(width: 480)
    }

    private func connect() {
        guard let url = NextcloudMount.davURL(server: server, user: user) else { return }
        working = true; error = nil
        Task {
            let point = await NextcloudMount.mount(url)
            working = false
            guard let point else {
                error = "Connexion impossible. Vérifie l'adresse, l'identifiant et le mot de passe.".loc
                return
            }
            dismiss()
            if local.addFolder(startingAt: point) { ui.showLocalAlbums = true }
        }
    }
}
