import Foundation

/// Keeps access to the folders the user picked in an open panel (music library, offline copies)
/// from one launch to the next.
///
/// In the App Sandbox (Mac App Store build), a saved path is not enough after a restart: the app
/// must keep a security-scoped bookmark of each picked folder and open it again at launch.
/// Outside the sandbox (build.sh, GitHub releases) the bookmarks are harmless: access to the
/// folders already works through their paths, which stay the reference everywhere else.
@MainActor
enum FolderAccess {
    private static let key = "folder-bookmarks"
    /// Folders opened during this session, by the path the rest of the app uses.
    private static var opened: [String: URL] = [:]

    /// Saved bookmarks, by path.
    private static var stored: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Remembers a folder the user just picked (the open panel grants access for this session only).
    static func remember(_ url: URL) {
        guard let data = try? url.bookmarkData(options: [.withSecurityScope],
                                               includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        var all = stored
        all[url.path] = data
        stored = all
        if opened[url.path] == nil, url.startAccessingSecurityScopedResource() { opened[url.path] = url }
    }

    /// Whether a bookmark was saved for this folder.
    static func isRemembered(_ path: String) -> Bool { stored[path] != nil }

    /// Forgets a folder removed from the library.
    static func forget(_ path: String) {
        var all = stored
        guard all.removeValue(forKey: path) != nil else { return }
        stored = all
        if let url = opened.removeValue(forKey: path) { url.stopAccessingSecurityScopedResource() }
    }

    /// Opens every remembered folder that can be reached now. Called at launch and when a disk
    /// or a network share is mounted or unmounted: folders whose disk went away are closed, so
    /// they can be opened again when it comes back. Never mounts a share nor asks for a password
    /// (the main thread must not wait for a server): unreachable folders are simply skipped.
    static func restore() {
        let fm = FileManager.default
        for (path, url) in opened where !fm.fileExists(atPath: path) {
            url.stopAccessingSecurityScopedResource()
            opened.removeValue(forKey: path)
        }
        var all = stored
        var refreshed = false
        for (path, data) in all where opened[path] == nil {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutMounting, .withoutUI],
                                     relativeTo: nil, bookmarkDataIsStale: &stale),
                  url.startAccessingSecurityScopedResource() else { continue }
            opened[path] = url
            if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope],
                                                        includingResourceValuesForKeys: nil, relativeTo: nil) {
                all[path] = fresh
                refreshed = true
            }
        }
        if refreshed { stored = all }
    }
}
