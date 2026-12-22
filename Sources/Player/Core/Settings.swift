import SwiftUI
import UserNotifications

enum Theme {
    static let accent = Color(red: 0.98, green: 0.24, blue: 0.36)
    static let party: [Color] = [
        Color(red: 0.98, green: 0.24, blue: 0.36), Color(red: 0.55, green: 0.32, blue: 0.98),
        Color(red: 0.13, green: 0.62, blue: 0.98), Color(red: 1.0, green: 0.62, blue: 0.10)
    ]
}

/// App settings, kept in the macOS preferences.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var opacity: Double { didSet { d.set(opacity, forKey: "opacity") } }
    @Published var notifications: Bool {
        didSet { d.set(notifications, forKey: "notifications"); if notifications { Notifier.ask() } }
    }
    @Published var visualizer: Bool { didSet { d.set(visualizer, forKey: "visualizer") } }
    @Published var miniOnTop: Bool { didSet { d.set(miniOnTop, forKey: "miniOnTop") } }
    /// Theme of the full player and the mini player.
    @Published var skin: PlayerSkin { didSet { d.set(skin.rawValue, forKey: "skin") } }
    @Published private(set) var favorites: [String] { didSet { d.set(favorites, forKey: "favorites") } }
    /// The welcome screens (permissions, first steps) have been seen.
    @Published var onboarded: Bool { didSet { d.set(onboarded, forKey: "onboarded") } }

    private init() {
        opacity = d.object(forKey: "opacity") as? Double ?? 0.85
        notifications = d.object(forKey: "notifications") as? Bool ?? true
        visualizer = d.object(forKey: "visualizer") as? Bool ?? true
        miniOnTop = d.object(forKey: "miniOnTop") as? Bool ?? true
        let savedSkin = PlayerSkin(rawValue: d.string(forKey: "skin") ?? "") ?? .standard
        // A theme left out of App Store builds (Pocket) falls back to the standard one.
        skin = PlayerSkin.allCases.contains(savedSkin) ? savedSkin : .standard
        favorites = d.stringArray(forKey: "favorites") ?? []
        onboarded = d.bool(forKey: "onboarded")
    }

    func isFavorite(_ s: Station) -> Bool { favorites.contains(s.url) }

    func toggleFavorite(_ s: Station) {
        if let i = favorites.firstIndex(of: s.url) { favorites.remove(at: i) } else { favorites.append(s.url) }
    }

    /// Favorites received from the other devices.
    func setFavorites(_ list: [String]) {
        if list != favorites { favorites = list }
    }

    func renameFavorite(from old: String, to new: String) {
        if let i = favorites.firstIndex(of: old) { favorites[i] = new }
    }
}

/// "New song" notifications.
@MainActor
enum Notifier {
    static func ask() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    static func post(title: String, body: String) {
        guard !NSApp.isActive else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "now-playing", content: c, trigger: nil))
    }
}

/// Windows and sheets opened from any view.
@MainActor
final class UIState: ObservableObject {
    enum Sheet: Identifiable {
        case editStation(Station, isNew: Bool)
        case searchRadio(String)
        case searchPodcast(String)
        case editPodcast(Podcast)
        case podcast(String)
        case localAlbum(String)
        case plexAlbum(PlexAlbum)
        case subsonicAlbum(SubsonicAlbum)
        case subsonicPlaylist(SubsonicPlaylist)
        case alarm
        case morning(MorningSource)
        case nextcloud

        var id: String {
            switch self {
            case .editStation(let s, let n): return "station-\(s.url)-\(n)"
            case .searchRadio: return "search-radio"
            case .searchPodcast: return "search-podcast"
            case .editPodcast(let p): return "edit-podcast-\(p.id)"
            case .podcast(let id): return "podcast-\(id)"
            case .localAlbum(let id): return "local-\(id)"
            case .plexAlbum(let a): return "plex-\(a.id)"
            case .subsonicAlbum(let a): return "subsonic-\(a.id)"
            case .subsonicPlaylist(let p): return "subsonic-pl-\(p.id)"
            case .alarm: return "alarm"
            case .morning(let m): return "morning-\(m.id)"
            case .nextcloud: return "nextcloud"
            }
        }
    }

    @Published var sheet: Sheet?
    /// At launch: reopen the full player, open when Player was quit during an episode.
    @Published var reopenPlayerWindow = false
    @Published var stationToDelete: Station?
    /// Shows the "Music server" section, where the import of a new folder can be followed.
    @Published var showLocalAlbums = false
}
