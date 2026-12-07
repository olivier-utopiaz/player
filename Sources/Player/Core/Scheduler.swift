import AppKit

/// Sleep timer: stops playback after a delay, with a fade over the last 30 seconds.
@MainActor
final class SleepTimer: ObservableObject {
    static let shared = SleepTimer()
    weak var engine: AudioEngine?

    @Published private(set) var endDate: Date?
    @Published private(set) var endOfTrack = false
    @Published private(set) var remaining: TimeInterval = 0

    private var timer: Timer?
    private var volumeBefore: Float?
    static let choices = [5, 15, 30, 45, 60, 90, 120]

    var isActive: Bool { endDate != nil || endOfTrack }

    var label: String {
        if endOfTrack { return "Fin du morceau".loc }
        guard endDate != nil else { return "" }
        let m = Int(ceil(remaining / 60))
        return m >= 60 ? String(format: "%d h %02d", m / 60, m % 60) : "\(m) min"
    }

    func start(minutes: Int) {
        cancel()
        endDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        remaining = TimeInterval(minutes * 60)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Stops at the end of the current track or episode.
    func startEndOfTrack() {
        cancel()
        endOfTrack = true
        engine?.stopAfterCurrent = true
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        if let v = volumeBefore { engine?.volume = v }
        volumeBefore = nil
        endDate = nil
        endOfTrack = false
        remaining = 0
        engine?.stopAfterCurrent = false
    }

    func finishedByTrackEnd() {
        endOfTrack = false
    }

    private func tick() {
        guard let end = endDate, let engine else { cancel(); return }
        remaining = max(0, end.timeIntervalSinceNow)
        if remaining <= 30, engine.isPlaying {
            if volumeBefore == nil { volumeBefore = engine.volume }
            engine.volume = (volumeBefore ?? 0.8) * Float(remaining / 30)
        }
        if remaining <= 0 {
            engine.pause()
            cancel()
        }
    }
}

/// Alarm settings, kept in the preferences.
struct AlarmConfig: Codable, Equatable {
    var enabled = false
    var hour = 7
    var minute = 30
    /// Days (1 = Sunday … 7 = Saturday, like the calendar). Empty: only once.
    var days: Set<Int> = [2, 3, 4, 5, 6]
    /// Chosen station (its URL). Empty: the first favorite, otherwise the last one played.
    var stationURL = ""
    var volume: Float = 0.6
    var gradual = true
    var keepAwake = true
}

/// Music alarm: starts a radio station at the set time, with the volume rising gently.
@MainActor
final class AlarmClock: ObservableObject {
    static let shared = AlarmClock()
    weak var engine: AudioEngine?

    @Published var config: AlarmConfig { didSet { save(); reschedule() } }
    @Published private(set) var nextFire: Date?

    private var timer: Timer?
    private var ramp: Timer?
    private var activity: NSObjectProtocol?

    private init() {
        if let data = UserDefaults.standard.data(forKey: "alarm"),
           let c = try? JSONDecoder().decode(AlarmConfig.self, from: data) { config = c } else { config = AlarmConfig() }
    }

    func start() {
        reschedule()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) { UserDefaults.standard.set(data, forKey: "alarm") }
    }

    private func reschedule() {
        nextFire = config.enabled ? Self.next(after: Date(), config: config) : nil
        // Prevents automatic sleep while an alarm is scheduled (the Mac must stay on).
        if config.enabled && config.keepAwake {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled],
                                                                  reason: "Réveil en musique programmé dans Player")
            }
        } else if let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }

    static func next(after now: Date, config: AlarmConfig) -> Date? {
        let cal = Calendar.current
        for offset in 0...7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: now),
                  let at = cal.date(bySettingHour: config.hour, minute: config.minute, second: 0, of: day),
                  at > now else { continue }
            if config.days.isEmpty || config.days.contains(cal.component(.weekday, from: at)) { return at }
        }
        return nil
    }

    private func check() {
        guard let fire = nextFire, Date() >= fire else { return }
        // An alarm missed by more than 10 minutes (Mac asleep) does not ring late.
        if Date().timeIntervalSince(fire) < 600 { ring() }
        if config.days.isEmpty { config.enabled = false } else { reschedule() }
    }

    /// Rings now (also used by the "Test" button).
    func ring() {
        guard let engine else { return }
        let station = engine.stations.first { $0.url == config.stationURL }
            ?? engine.stations.first { AppSettings.shared.isFavorite($0) }
            ?? engine.stations.first { $0.url == UserDefaults.standard.string(forKey: "last") }
            ?? engine.stations.first
        guard let station else { return }
        ramp?.invalidate()
        let target = config.volume
        engine.volume = config.gradual ? min(0.05, target) : target
        engine.play(station: station)
        NSApp.activate(ignoringOtherApps: true)
        Notifier.post(title: "Bonjour ! ☀️".loc, body: String(localized: "Réveil en musique avec \(station.cleanTitle)"))
        guard config.gradual else { return }
        // The volume rises over 90 seconds.
        let start = Date()
        ramp = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                let f = Float(min(1, Date().timeIntervalSince(start) / 90))
                engine.volume = max(0.05, target * f)
                if f >= 1 { t.invalidate(); self?.ramp = nil }
            }
        }
    }

    var summary: String {
        guard config.enabled, let next = nextFire else { return "Réveil désactivé".loc }
        let f = DateFormatter()
        f.locale = Locale.app
        let time = next.formatted(date: .omitted, time: .shortened)
        f.dateFormat = "EEEE"
        let when = Calendar.current.isDateInToday(next) ? String(localized: "aujourd'hui à \(time)")
            : Calendar.current.isDateInTomorrow(next) ? String(localized: "demain à \(time)")
            : String(localized: "\(f.string(from: next)) à \(time)")
        return String(localized: "Prochain réveil \(when)")
    }
}

/// Lets the menu bar menu open a sheet in the main window.
@MainActor
enum UIStateBridge {
    static weak var ui: UIState?
    static func openAlarm() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { ui?.sheet = .alarm } }
    }
}
