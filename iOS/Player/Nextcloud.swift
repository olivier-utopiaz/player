import Foundation
import Security
import SwiftUI

/// Un compte Nextcloud. Le mot de passe d'application (créé par Nextcloud lors de la connexion,
/// révocable à tout moment depuis Nextcloud) est rangé dans le trousseau de l'iPhone.
struct NextcloudAccount: Codable, Hashable, Identifiable {
    var server: String      // https://cloud.exemple.fr
    var loginName: String
    var userID: String
    var id: String { loginName + "@" + server }
    /// Racine WebDAV des fichiers de l'utilisateur.
    var davRoot: URL? { URL(string: server)?.appendingPathComponent("remote.php/dav/files").appendingPathComponent(userID) }
}

/// Lecture en direct depuis Nextcloud (WebDAV) : rien n'est téléchargé avant l'écoute.
enum Nextcloud {
    // MARK: Comptes

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [NextcloudAccount: String]?

    static var accounts: [NextcloudAccount] {
        guard let data = UserDefaults.standard.data(forKey: "nextcloud-accounts"),
              let list = try? JSONDecoder().decode([NextcloudAccount].self, from: data) else { return [] }
        return list
    }

    static func save(_ account: NextcloudAccount, password: String) {
        NextcloudKeychain.set(password, for: account.id)
        var list = accounts.filter { $0.id != account.id }
        list.append(account)
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: "nextcloud-accounts") }
        lock.lock(); cache = nil; lock.unlock()
    }

    static func forget(_ account: NextcloudAccount) {
        NextcloudKeychain.delete(account.id)
        let list = accounts.filter { $0.id != account.id }
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: "nextcloud-accounts") }
        lock.lock(); cache = nil; lock.unlock()
    }

    /// En-tête d'authentification pour une adresse d'un serveur Nextcloud connu, sinon nil.
    static func headers(for url: URL) -> [String: String]? {
        lock.lock()
        if cache == nil {
            var c: [NextcloudAccount: String] = [:]
            for a in accounts { if let p = NextcloudKeychain.get(a.id) { c[a] = p } }
            cache = c
        }
        let all = cache ?? [:]
        lock.unlock()
        let s = url.absoluteString
        for (a, password) in all {
            guard let root = a.davRoot?.absoluteString, s.hasPrefix(root) || s.hasPrefix(a.server + "/index.php") else { continue }
            let token = Data("\(a.loginName):\(password)".utf8).base64EncodedString()
            return ["Authorization": "Basic \(token)", "OCS-APIRequest": "true"]
        }
        return nil
    }

    static func owns(_ url: URL) -> Bool { headers(for: url) != nil }

    /// Télécharge un petit fichier (pochette) avec l'authentification.
    static func download(_ url: URL) async -> Data? {
        var req = URLRequest(url: url, timeoutInterval: 30)
        headers(for: url)?.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 500 < 400 else { return nil }
        return data
    }

    /// Envoie un fichier sur Nextcloud (pochette enregistrée dans le dossier de l'album).
    static func upload(_ data: Data, to url: URL) async -> Bool {
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "PUT"
        req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        headers(for: url)?.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        guard let (_, resp) = try? await URLSession.shared.upload(for: req, from: data) else { return false }
        return ((resp as? HTTPURLResponse)?.statusCode ?? 500) < 300
    }

    // MARK: Dossiers (WebDAV PROPFIND)

    static func list(_ dir: URL) async -> [FolderEntry]? {
        var url = dir
        if !url.absoluteString.hasSuffix("/") { url = URL(string: url.absoluteString + "/") ?? url }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "PROPFIND"
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        headers(for: url)?.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        req.httpBody = Data("""
        <?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>
        """.utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 207 else { return nil }
        let parser = DAVParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.shouldProcessNamespaces = true
        xml.parse()
        let selfPath = url.path.removingPercentEncoding ?? url.path
        var out: [FolderEntry] = []
        for r in parser.responses {
            let path = (r.href.removingPercentEncoding ?? r.href)
            let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
            if trimmed == (selfPath.hasSuffix("/") ? String(selfPath.dropLast()) : selfPath) { continue }
            let name = (trimmed as NSString).lastPathComponent
            guard !name.hasPrefix(".") else { continue }
            let e = FolderEntry(name: name, isDir: r.isCollection)
            if e.isDir || e.isAudio || e.isImage { out.append(e) }
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Connexion sans saisir de mot de passe (Login Flow v2)

    struct Pending { var loginURL: URL; var pollURL: URL; var token: String }

    static func normalize(server: String) -> String? {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/index.php") { s = String(s.dropLast(10)) }
        return URL(string: s) == nil ? nil : s
    }

    static func startLogin(server: String) async throws -> Pending {
        guard let url = URL(string: server + "/index.php/login/v2") else { throw NextcloudError.address }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("Player (iPhone)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let login = (json["login"] as? String).flatMap(URL.init(string:)),
              let poll = json["poll"] as? [String: Any],
              let token = poll["token"] as? String,
              let endpoint = (poll["endpoint"] as? String).flatMap(URL.init(string:)) else { throw NextcloudError.notNextcloud }
        return Pending(loginURL: login, pollURL: endpoint, token: token)
    }

    /// Attend que la connexion soit validée dans Safari (20 minutes au plus).
    static func waitForLogin(_ p: Pending) async throws -> NextcloudAccount {
        let deadline = Date().addingTimeInterval(20 * 60)
        while Date() < deadline {
            try Task.checkCancellation()
            var req = URLRequest(url: p.pollURL, timeoutInterval: 20)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("token=\(p.token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? p.token)".utf8)
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let server = (json["server"] as? String).flatMap({ normalize(server: $0) }),
               let login = json["loginName"] as? String,
               let password = json["appPassword"] as? String {
                let id = await userID(server: server, login: login, password: password) ?? login
                let account = NextcloudAccount(server: server, loginName: login, userID: id)
                save(account, password: password)
                return account
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw NextcloudError.timeout
    }

    /// L'identifiant WebDAV peut différer du nom de connexion (connexion par e-mail).
    private static func userID(server: String, login: String, password: String) async -> String? {
        guard let url = URL(string: server + "/ocs/v1.php/cloud/user?format=json") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Basic " + Data("\(login):\(password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        req.setValue("true", forHTTPHeaderField: "OCS-APIRequest")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ocs = json["ocs"] as? [String: Any], let d = ocs["data"] as? [String: Any] else { return nil }
        return d["id"] as? String
    }
}

enum NextcloudError: LocalizedError {
    case address, notNextcloud, timeout
    var errorDescription: String? {
        switch self {
        case .address: return "Cette adresse ne semble pas valide.".loc
        case .notNextcloud: return "Aucun serveur Nextcloud ne répond à cette adresse. Vérifie‑la (par exemple cloud.exemple.fr).".loc
        case .timeout: return "La connexion n'a pas été validée à temps. Recommence.".loc
        }
    }
}

/// Lit la réponse WebDAV : une entrée par fichier ou dossier.
private final class DAVParser: NSObject, XMLParserDelegate {
    struct Response { var href = ""; var isCollection = false }
    var responses: [Response] = []
    private var current: Response?
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "response" { current = Response() }
        if name == "collection" { current?.isCollection = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "href" { current?.href = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if name == "response", let c = current { responses.append(c); current = nil }
    }
}

/// Trousseau de l'iPhone : seul Player peut lire ce qu'il y range.
enum NextcloudKeychain {
    private static let service = "net.utopiaz.player.nextcloud"

    static func set(_ value: String, for account: String) {
        delete(account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: Écran de connexion

/// Connexion à Nextcloud : l'adresse du serveur, puis validation dans Safari, puis choix du dossier de musique.
struct NextcloudConnectView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var library: FolderLibrary
    @State private var server = UserDefaults.standard.string(forKey: "nextcloud-last-server") ?? ""
    @State private var step = Step.address
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    enum Step: Equatable { case address, waiting, choose(NextcloudAccount) }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .address: address
                case .waiting: waiting
                case .choose(let a): NextcloudPicker(account: a, rel: "") { rel in
                    Task {
                        await library.addRemote(account: a, rel: rel)
                        dismiss()
                    }
                }
                }
            }
            .navigationTitle("Nextcloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { task?.cancel(); dismiss() } } }
        }
    }

    private var address: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Color(red: 0, green: 0.51, blue: 0.79), Color(red: 0.18, green: 0.75, blue: 0.95)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "cloud.fill").font(.system(size: 40)).foregroundStyle(.white)
                }
                .frame(width: 96, height: 96)
                .padding(.top, 24)
                VStack(spacing: 8) {
                    Text("Écoute ta musique en direct").font(.title2.weight(.bold))
                    Text("Player lit tes albums sur ton Nextcloud sans les télécharger avant. Tu te connectes dans Safari : Player ne voit jamais ton mot de passe.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                TextField("cloud.exemple.fr", text: $server)
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .submitLabel(.go)
                    .onSubmit(connect)
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.orange)
                }
                Button(action: connect) {
                    Text("Continuer").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent).clipShape(Capsule())
                .disabled(Nextcloud.normalize(server: server) == nil)
            }
            .padding(.horizontal, 24)
        }
    }

    private var waiting: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text("Valide la connexion dans Safari").font(.headline)
            Text("Connecte‑toi à Nextcloud, touche « Autoriser l'accès », puis reviens dans Player.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func connect() {
        guard let s = Nextcloud.normalize(server: server) else { return }
        UserDefaults.standard.set(server, forKey: "nextcloud-last-server")
        error = nil
        task = Task {
            do {
                let pending = try await Nextcloud.startLogin(server: s)
                step = .waiting
                openURL(pending.loginURL)
                let account = try await Nextcloud.waitForLogin(pending)
                step = .choose(account)
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
                step = .address
            }
        }
    }
}

/// Choix du dossier de musique sur Nextcloud, dossier par dossier.
struct NextcloudPicker: View {
    let account: NextcloudAccount
    let rel: String
    let onChoose: (String) -> Void
    @State private var entries: [FolderEntry]?

    private var dir: URL? { rel.isEmpty ? account.davRoot : account.davRoot?.appendingPathComponent(rel) }

    var body: some View {
        List {
            Section {
                Button { onChoose(rel) } label: {
                    Label(rel.isEmpty ? "Choisir tout mon Nextcloud" : "Choisir « \((rel as NSString).lastPathComponent) »",
                          systemImage: "checkmark.circle.fill")
                        .font(.headline)
                }
            } footer: {
                Text("Choisis le dossier qui contient tes styles, artistes ou albums, par exemple « Musique ».")
            }
            Section {
                if let entries {
                    let dirs = entries.filter(\.isDir)
                    if dirs.isEmpty { Text("Aucun sous-dossier").foregroundStyle(.secondary) }
                    ForEach(dirs, id: \.name) { d in
                        NavigationLink {
                            NextcloudPicker(account: account, rel: rel.isEmpty ? d.name : rel + "/" + d.name, onChoose: onChoose)
                        } label: {
                            Label(d.name, systemImage: "folder.fill")
                        }
                    }
                } else {
                    HStack { ProgressView(); Text("Ouverture…").foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle(rel.isEmpty ? account.server.replacingOccurrences(of: "https://", with: "") : (rel as NSString).lastPathComponent)
        .task { if let dir { entries = await Nextcloud.list(dir) ?? [] } }
    }
}
