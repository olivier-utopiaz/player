import AVFoundation
import SwiftUI
import UserNotifications

/// A recorded show, stored in Files › On My iPhone › Player › Enregistrements.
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

/// A scheduled recording, like a VCR.
struct ScheduledRecording: Identifiable, Codable, Hashable {
    var id = UUID()
    var stationURL: String
    var station: String
    var start: Date
    var minutes: Int
}

/// Records a radio stream to a file, whether you are listening to it or not.
@MainActor
final class Recorder: ObservableObject {
    static let shared = Recorder()

    struct Active { var station: Station; var started: Date; var stopAt: Date?; var bytes: Int64 = 0 }

    @Published private(set) var active: Active?
    @Published private(set) var recordings: [Recording] = []
    @Published private(set) var scheduled: [ScheduledRecording] = []
    @Published var message: String?

    nonisolated static let folder: URL = {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Enregistrements", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private static var indexFile: URL { folder.appendingPathComponent(".enregistrements.json") }

    private var capture: StreamCapture?
    private var stopTask: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?
    private let keeper = SilenceKeeper()

    private init() {
        if let data = try? Data(contentsOf: Self.indexFile),
           let list = try? JSONDecoder().decode([Recording].self, from: data) {
            recordings = list.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        }
        // Radio recording is not part of App Store builds (App Review guideline 5.2.3):
        // recordings scheduled with a build made from source never start there.
        #if !APP_STORE
        if let data = UserDefaults.standard.data(forKey: "recordings-scheduled"),
           let list = try? JSONDecoder().decode([ScheduledRecording].self, from: data) {
            scheduled = list.filter { $0.start.addingTimeInterval(Double($0.minutes) * 60) > Date() }
        }
        watch()
        #endif
    }

    var isRecording: Bool { active != nil }
    func isRecording(_ s: Station) -> Bool { active?.station.url == s.url }

    // MARK: Record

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
        keeper.start()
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
        updateKeeper()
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

    // MARK: Schedule

    func schedule(_ s: Station, at date: Date, minutes: Int) {
        scheduled.append(ScheduledRecording(stationURL: s.url, station: s.cleanTitle, start: date, minutes: minutes))
        scheduled.sort { $0.start < $1.start }
        saveScheduled()
        NotificationPermission.request([.alert, .sound])
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Enregistrement de \(s.cleanTitle)")
        content.body = "Il commence maintenant. Si Player était fermé, touche cette alerte pour le lancer.".loc
        content.sound = .default
        content.categoryIdentifier = NotificationRouter.artistCategory
        content.userInfo = ["record": s.url, "minutes": minutes]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "enregistrement-" + scheduled.last!.id.uuidString, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        updateKeeper()
    }

    func unschedule(_ r: ScheduledRecording) {
        scheduled.removeAll { $0.id == r.id }
        saveScheduled()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["enregistrement-" + r.id.uuidString])
        updateKeeper()
    }

    private func saveScheduled() {
        if let data = try? JSONEncoder().encode(scheduled) { UserDefaults.standard.set(data, forKey: "recordings-scheduled") }
    }

    /// Checks every 15 seconds whether a scheduled recording should start.
    private func watch() {
        watchTask = Task {
            while !Task.isCancelled {
                if let due = scheduled.first(where: { $0.start <= Date() }) {
                    scheduled.removeAll { $0.id == due.id }
                    saveScheduled()
                    let end = due.start.addingTimeInterval(Double(due.minutes) * 60)
                    let left = Int(end.timeIntervalSinceNow / 60)
                    if left > 0, let s = StationStore.shared.stations.first(where: { $0.url == due.stationURL }) {
                        await start(s, minutes: left)
                    }
                }
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }

    /// Started from the alert: the app was closed at the scheduled time.
    func startFromNotification(stationURL: String, minutes: Int) {
        guard active == nil, let s = StationStore.shared.stations.first(where: { $0.url == stationURL }) else { return }
        scheduled.removeAll { $0.stationURL == stationURL && $0.start <= Date() }
        saveScheduled()
        Task { await start(s, minutes: minutes) }
    }

    /// Player stays awake (inaudible silence) during a recording, or in the 12 hours before a scheduled recording.
    private func updateKeeper() {
        let soon = scheduled.contains { $0.start.timeIntervalSinceNow < 12 * 3600 }
        if active != nil || soon { keeper.start() } else { keeper.stop() }
    }
}

/// Copies a radio's raw stream to a file (without the ICY metadata).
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

// MARK: Screens

/// Red "ENR" badge with the duration, in the full player.
struct RecordingBadge: View {
    @ObservedObject private var recorder = Recorder.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let a = recorder.active {
            HStack(spacing: 6) {
                // A steady dot with Reduce Motion: no endless blinking.
                Circle().fill(.red).frame(width: 8, height: 8)
                    .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.3]) { c, o in c.opacity(o) } animation: { _ in .easeInOut(duration: 0.8) }
                Text("ENR").font(.caption2.weight(.heavy))
                Text(a.started, style: .timer).font(.caption.monospacedDigit())
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(.red.opacity(0.22), in: Capsule())
            .foregroundStyle(.white)
        }
    }
}

struct RecordingsView: View {
    @ObservedObject private var recorder = Recorder.shared
    @EnvironmentObject private var engine: AudioEngine
    @State private var scheduling = false

    var body: some View {
        List {
            if let a = recorder.active {
                Section {
                    HStack(spacing: 14) {
                        StationLogo(station: a.station, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(a.station.cleanTitle).font(.headline)
                            HStack(spacing: 6) {
                                Circle().fill(.red).frame(width: 7, height: 7)
                                Text(a.started, style: .timer).monospacedDigit()
                                Text("· " + ByteCountFormatter.string(fromByteCount: a.bytes, countStyle: .file))
                            }
                            .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Arrêter") { recorder.stop() }.buttonStyle(.borderedProminent).tint(.red)
                    }
                } header: { Text("En cours") }
            }
            if !recorder.scheduled.isEmpty {
                Section("Programmés") {
                    ForEach(recorder.scheduled) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.station).font(.body.weight(.medium))
                            Text(r.start.formatted(.dateTime.weekday(.wide).day().month().hour().minute().locale(Locale.app))
                                 + " · \(r.minutes) min").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .swipeActions { Button(role: .destructive) { recorder.unschedule(r) } label: { Label("Annuler", systemImage: "xmark") } }
                    }
                }
            }
            Section {
                ForEach(recorder.recordings) { r in
                    Button { engine.play([r.item]) } label: {
                        HStack(spacing: 12) {
                            CoverImage(url: r.image, size: 48, corner: 8, placeholder: "record.circle")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.body.weight(.medium)).lineLimit(2)
                                Text(shortDuration(r.duration)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if engine.current?.id == r.item.id {
                                Image(systemName: "waveform").foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button(role: .destructive) { recorder.delete(r) } label: { Label("Supprimer", systemImage: "trash") }
                        ShareLink(item: r.url) { Label("Partager", systemImage: "square.and.arrow.up") }.tint(.blue)
                    }
                }
            } header: {
                if !recorder.recordings.isEmpty { Text("Enregistrées") }
            } footer: {
                Text("Pendant l'écoute d'une radio, touche ••• puis « Enregistrer ». Les fichiers sont dans Fichiers › Sur mon iPhone › Player › Enregistrements. Pour un enregistrement programmé, laisse Player ouvert ou en arrière‑plan : une alerte te prévient à l'heure prévue.")
            }
        }
        .navigationTitle("Enregistrements")
        .overlay {
            if recorder.recordings.isEmpty && recorder.scheduled.isEmpty && recorder.active == nil {
                ContentUnavailableView("Aucun enregistrement", systemImage: "record.circle",
                                       description: Text("Enregistre une émission pendant que tu l'écoutes, ou programme‑la comme un magnétoscope."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { scheduling = true } label: { Image(systemName: "calendar.badge.plus") }
                    .accessibilityLabel("Programmer un enregistrement")
            }
        }
        .sheet(isPresented: $scheduling) { ScheduleRecordingView() }
    }
}

struct ScheduleRecordingView: View {
    @EnvironmentObject private var store: StationStore
    @Environment(\.dismiss) private var dismiss
    @State private var stationURL = ""
    @State private var date = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
    @State private var minutes = 60

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Radio", selection: $stationURL) {
                        ForEach(store.favoriteStations + store.stations.filter { !store.isFavorite($0) }) { s in
                            Text(s.cleanTitle).tag(s.url)
                        }
                    }
                    DatePicker("Début", selection: $date, in: Date()...)
                    Picker("Durée", selection: $minutes) {
                        ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { m in
                            Text(m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)").tag(m)
                        }
                    }
                } footer: {
                    NotificationHint(reason: "En programmant, Player te demandera d'afficher des notifications : si l'app est fermée à l'heure prévue, une alerte te permet de lancer l'enregistrement.")
                }
            }
            .navigationTitle("Programmer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Programmer") {
                        if let s = store.stations.first(where: { $0.url == stationURL }) {
                            Recorder.shared.schedule(s, at: date, minutes: minutes)
                        }
                        dismiss()
                    }
                    .disabled(stationURL.isEmpty)
                }
            }
            .onAppear {
                if stationURL.isEmpty { stationURL = AudioEngine.shared.station?.url ?? store.favoriteStations.first?.url ?? store.stations.first?.url ?? "" }
            }
        }
    }
}
