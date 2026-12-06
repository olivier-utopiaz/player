import AVFoundation
import AppKit
import SwiftUI
import UserNotifications

/// Une émission enregistrée, rangée dans Musique › Player Enregistrements.
struct Recording: Identifiable, Codable, Hashable {
    var file: String
    var station: String
    var stationURL: String
    var start: Date
    var duration: Double
    var image: String?
    var id: String { file }

    var url: URL { Recorder.folder.appendingPathComponent(file) }

    var title: String {
        "\(station), " + start.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()
            .locale(Locale.app))
    }

    var item: MediaItem {
        MediaItem(id: "enregistrement-" + file, kind: .episode, title: title, subtitle: "Enregistrement".loc,
                  streamURL: url.absoluteString, artworkURL: image, duration: duration)
    }
}

/// Un enregistrement programmé, comme un magnétoscope.
struct ScheduledRecording: Identifiable, Codable, Hashable {
    var id = UUID()
    var stationURL: String
    var station: String
    var start: Date
    var minutes: Int
}

/// Enregistre le flux d'une radio dans un fichier, pendant qu'on l'écoute ou non.
@MainActor
final class Recorder: ObservableObject {
    static let shared = Recorder()

    struct Active { var station: Station; var started: Date; var stopAt: Date?; var bytes: Int64 = 0 }

    @Published private(set) var active: Active?
    @Published private(set) var recordings: [Recording] = []
    @Published private(set) var scheduled: [ScheduledRecording] = []
    @Published var message: String?

    nonisolated static let folder: URL = {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/Player Enregistrements", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private static var indexFile: URL { folder.appendingPathComponent(".enregistrements.json") }

    private var capture: StreamCapture?
    private var stopTask: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?

    private init() {
        if let data = try? Data(contentsOf: Self.indexFile),
           let list = try? JSONDecoder().decode([Recording].self, from: data) {
            recordings = list.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        }
        if let data = UserDefaults.standard.data(forKey: "recordings-scheduled"),
           let list = try? JSONDecoder().decode([ScheduledRecording].self, from: data) {
            scheduled = list.filter { $0.start.addingTimeInterval(Double($0.minutes) * 60) > Date() }
        }
        watch()
    }

    var isRecording: Bool { active != nil }
    func isRecording(_ s: Station) -> Bool { active?.station.url == s.url }

    // MARK: Enregistrer

    func start(_ s: Station, minutes: Int? = nil) async {
        guard active == nil else { message = "Un enregistrement est déjà en cours.".loc; return }
        guard let url = await StreamResolver.resolve(s.url) else { message = String(localized: "Lien invalide pour \(s.cleanTitle)."); return }
        if url.pathExtension.lowercased() == "m3u8" {
            message = String(localized: "\(s.cleanTitle) diffuse par petits morceaux (HLS) : Player ne sait pas encore l'enregistrer.")
            return
        }
        let base = Naming.slug(s.cleanTitle) + "-" + Self.stamp.string(from: Date())
        let c = StreamCapture(url: url, folder: Self.folder, baseName: base)
        c.onBytes = { [weak self] n in Task { @MainActor in self?.active?.bytes = n } }
        c.onEnd = { [weak self] error in Task { @MainActor in self?.finished(error: error) } }
        capture = c
        active = Active(station: s, started: Date(), stopAt: minutes.map { Date().addingTimeInterval(Double($0) * 60) })
        c.start()
        if let minutes {
            stopTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
                if !Task.isCancelled { self.stop() }
            }
        }
    }

    func stop() {
        stopTask?.cancel()
        capture?.stop()
    }

    private func finished(error: String?) {
        guard let a = active, let c = capture else { return }
        let duration = Date().timeIntervalSince(a.started)
        if let file = c.fileName, a.bytes > 16_000 {
            recordings.insert(Recording(file: file, station: a.station.cleanTitle, stationURL: a.station.url, start: a.started,
                                        duration: duration, image: a.station.image.isEmpty ? nil : a.station.image), at: 0)
            save()
        } else if let file = c.fileName {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(file))
        }
        if let error { message = error }
        active = nil; capture = nil
    }

    func delete(_ r: Recording) {
        try? FileManager.default.removeItem(at: r.url)
        recordings.removeAll { $0.id == r.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(recordings) { try? data.write(to: Self.indexFile, options: .atomic) }
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HH'h'mm"
        return f
    }()

    // MARK: Programmer

    func schedule(_ s: Station, at date: Date, minutes: Int) {
        scheduled.append(ScheduledRecording(stationURL: s.url, station: s.cleanTitle, start: date, minutes: minutes))
        scheduled.sort { $0.start < $1.start }
        saveScheduled()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Enregistrement de \(s.cleanTitle)")
        content.body = "Il commence maintenant. Si Player était fermé, clique sur cette alerte pour le lancer.".loc
        content.sound = .default
        content.categoryIdentifier = NotificationRouter.artistCategory
        content.userInfo = ["record": s.url, "minutes": minutes]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "enregistrement-" + scheduled.last!.id.uuidString, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }

    func unschedule(_ r: ScheduledRecording) {
        scheduled.removeAll { $0.id == r.id }
        saveScheduled()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["enregistrement-" + r.id.uuidString])
    }

    private func saveScheduled() {
        if let data = try? JSONEncoder().encode(scheduled) { UserDefaults.standard.set(data, forKey: "recordings-scheduled") }
    }

    /// Vérifie toutes les 15 secondes s'il faut lancer un enregistrement programmé.
    private func watch() {
        watchTask = Task {
            while !Task.isCancelled {
                if let due = scheduled.first(where: { $0.start <= Date() }) {
                    scheduled.removeAll { $0.id == due.id }
                    saveScheduled()
                    let end = due.start.addingTimeInterval(Double(due.minutes) * 60)
                    let left = Int(end.timeIntervalSinceNow / 60)
                    if left > 0, let s = (Hub.store?.stations ?? []).first(where: { $0.url == due.stationURL }) {
                        await start(s, minutes: left)
                    }
                }
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }

    /// Lancé depuis l'alerte : l'app était fermée à l'heure prévue.
    func startFromNotification(stationURL: String, minutes: Int) {
        guard active == nil, let s = (Hub.store?.stations ?? []).first(where: { $0.url == stationURL }) else { return }
        scheduled.removeAll { $0.stationURL == stationURL && $0.start <= Date() }
        saveScheduled()
        Task { await start(s, minutes: minutes) }
    }

}

/// Copie le flux brut d'une radio dans un fichier (sans les métadonnées ICY).
final class StreamCapture: NSObject, URLSessionDataDelegate {
    var onBytes: ((Int64) -> Void)?
    var onEnd: ((String?) -> Void)?
    private(set) var fileName: String?

    private let url: URL
    private let folder: URL
    private let baseName: String
    private var handle: FileHandle?
    private var bytes: Int64 = 0
    private var lastReport = Date.distantPast
    private var session: URLSession?
    private var stopped = false

    init(url: URL, folder: URL, baseName: String) {
        self.url = url; self.folder = folder; self.baseName = baseName
    }

    func start() {
        let s = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        session = s
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone) Player/1.0", forHTTPHeaderField: "User-Agent")
        s.dataTask(with: req).resume()
    }

    func stop() {
        stopped = true
        session?.invalidateAndCancel()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let type = (response.mimeType ?? "").lowercased()
        let ext: String
        switch type {
        case let t where t.contains("aac") || t.contains("mp4"): ext = "aac"
        case let t where t.contains("ogg") || t.contains("opus"): ext = "ogg"
        case let t where t.contains("flac"): ext = "flac"
        default: ext = "mp3"
        }
        let name = baseName + "." + ext
        let dest = folder.appendingPathComponent(name)
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        handle = try? FileHandle(forWritingTo: dest)
        fileName = name
        completionHandler(handle == nil ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        try? handle?.write(contentsOf: data)
        bytes += Int64(data.count)
        if Date().timeIntervalSince(lastReport) > 1 {
            lastReport = Date()
            onBytes?(bytes)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        try? handle?.close()
        handle = nil
        onBytes?(bytes)
        let message = stopped || error == nil ? nil : "L'enregistrement s'est arrêté : la radio ne répond plus.".loc
        onEnd?(message)
    }
}

