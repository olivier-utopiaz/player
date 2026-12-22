import AppIntents
import AVFoundation
import SwiftUI
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Alarm settings: time, days, station, gradual volume.
struct AlarmSettings: Codable, Equatable {
    var enabled = false
    var hour = 7
    var minute = 0
    /// Days of the week (1 = Sunday … 7 = Saturday). Empty: only once.
    var days: Set<Int> = [2, 3, 4, 5, 6]
    var stationURL: String?
    var gradual = true
    /// The station starts by itself at the set time, launched by an automation of the Shortcuts app
    /// (`StartAlarmRadioIntent`). The system alarm then only rings if the radio did not start.
    var direct = false

    init() {}

    /// Alarms saved by earlier versions have no `direct` value: they must stay readable.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        hour = try c.decode(Int.self, forKey: .hour)
        minute = try c.decode(Int.self, forKey: .minute)
        days = try c.decode(Set<Int>.self, forKey: .days)
        stationURL = try c.decodeIfPresent(String.self, forKey: .stationURL)
        gradual = try c.decode(Bool.self, forKey: .gradual)
        direct = try c.decodeIfPresent(Bool.self, forKey: .direct) ?? false
    }

    static func saved() -> AlarmSettings {
        UserDefaults.standard.data(forKey: "alarm")
            .flatMap { try? JSONDecoder().decode(AlarmSettings.self, from: $0) } ?? AlarmSettings()
    }

    /// Minutes between the start of the radio and the backup alarm: long enough to connect, retry
    /// and reach full volume (90 seconds with the gradual volume).
    static let backupDelay = 2

    /// When the system alarm rings: at the set time, or a little later when the radio starts by itself.
    /// Just before midnight, the backup falls on the following day.
    var systemAlarmTime: (hour: Int, minute: Int, days: Set<Int>) {
        guard direct else { return (hour, minute, days) }
        let total = hour * 60 + minute + Self.backupDelay
        return (total / 60 % 24, total % 60, total < 24 * 60 ? days : Set(days.map { $0 % 7 + 1 }))
    }
}

/// Music alarm.
/// iOS does not let an app start a stream by itself while it is suspended, and App Review does not allow
/// keeping an app awake with a silent sound (guideline 2.5.4). So:
/// - on iOS 26 and later, AlarmKit rings at the set time, even when Player is closed, with a
///   "Listen to the radio" button that opens Player and starts the station;
/// - on iOS 17 to 25, a local notification rings at the set time and starts the station when touched.
/// In both cases, if Player happens to be running at that time, it starts the station itself
/// (on iOS 26, this also stops the system alarm).
/// With the "start the radio directly" option (iOS 26 and later), a "Time of Day" automation of the Shortcuts
/// app launches Player at the set time (`StartAlarmRadioIntent`): the station starts without touching anything.
/// The system alarm is scheduled two minutes later, and only cancelled once the radio has really been heard.
@MainActor
final class AlarmClock: ObservableObject {
    static let shared = AlarmClock()

    @Published var settings: AlarmSettings {
        didSet {
            guard settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "alarm") }
            if settings.enabled, !oldValue.enabled, !Self.usesSystemAlarm { requestNotifications() }
            reschedule()
        }
    }
    @Published private(set) var nextFire: Date?
    /// Last time the Shortcuts automation ran, so that the person can check their setup.
    @Published private(set) var lastAutomation = UserDefaults.standard.object(forKey: "alarm-automation-last") as? Date

    private var task: Task<Void, Never>?
    /// Direct start: makes sure the radio is heard before the backup alarm is cancelled.
    private var watch: Task<Void, Never>?
    /// Identifier of the one-time notification; repeating ones add the weekday ("player-alarm-2").
    nonisolated static let notificationID = "player-alarm"
    private static var allNotificationIDs: [String] { [notificationID] + (1...7).map { "\(notificationID)-\($0)" } }
    /// Last time the alarm started the station, so that two ways of ringing (Player opening,
    /// the alarm's button, the notification) do not start it twice.
    private var lastRing: Date?

    private init() {
        settings = AlarmSettings.saved()
        // Opened by the backup notification? We ring first, otherwise we schedule.
        if !catchUp() { reschedule() }
    }

    var station: Station? {
        let list = StationStore.shared.loaded().stations
        return list.first { $0.url == settings.stationURL }
            ?? StationStore.shared.favoriteStations.first ?? list.first
    }

    /// Next ring after `date`.
    func nextDate(after date: Date = Date()) -> Date? {
        let cal = Calendar.current
        for offset in 0...7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: date),
                  let fire = cal.date(bySettingHour: settings.hour, minute: settings.minute, second: 0, of: day),
                  fire > date else { continue }
            if settings.days.isEmpty || settings.days.contains(cal.component(.weekday, from: fire)) { return fire }
        }
        return nil
    }

    func reschedule() {
        task?.cancel()
        watch?.cancel()
        watch = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Self.allNotificationIDs)
        cancelSystemAlarm()
        guard settings.enabled, let fire = nextDate() else {
            nextFire = nil
            UserDefaults.standard.removeObject(forKey: "alarm-pending")
            return
        }
        nextFire = fire
        UserDefaults.standard.set(fire.timeIntervalSince1970, forKey: "alarm-pending")

        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let s = settings
            task = Task {
                if !(await SystemAlarm.schedule(Self.systemSchedule(for: s, next: fire))) {
                    // Alarms refused in the system settings: fall back to notifications.
                    guard !Task.isCancelled else { return }
                    self.requestNotifications()
                    self.scheduleNotifications(at: fire)
                }
                await self.ringWhenRunning(at: fire)
            }
            return
        }
        #endif
        scheduleNotifications(at: fire)
        task = Task { await self.ringWhenRunning(at: fire) }
    }

    /// Notifications at the set time: one for a one-time alarm, one repeating per day otherwise, so that
    /// the alarm keeps ringing on the following days even if Player stays closed. Touching one opens Player,
    /// which starts the station (`NotificationRouter`, `catchUp`).
    private func scheduleNotifications(at fire: Date) {
        let content = UNMutableNotificationContent()
        content.title = "⏰ Réveil Player".loc
        content.body = String(localized: "Touche ici pour lancer \(station?.cleanTitle ?? "ta radio".loc).")
        content.sound = .default
        let center = UNUserNotificationCenter.current()
        if settings.days.isEmpty {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(identifier: Self.notificationID, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            return
        }
        for day in settings.days where (1...7).contains(day) {
            let comps = DateComponents(hour: settings.hour, minute: settings.minute, weekday: day)
            center.add(UNNotificationRequest(identifier: "\(Self.notificationID)-\(day)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
        }
    }

    /// If Player is still running at the set time (for example while playing), it starts the station itself.
    private func ringWhenRunning(at fire: Date) async {
        try? await Task.sleep(nanoseconds: UInt64(max(0, fire.timeIntervalSinceNow) * 1_000_000_000))
        // Already started by the Shortcuts automation.
        guard !Task.isCancelled, watch == nil else { return }
        ring()
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private static func systemSchedule(for s: AlarmSettings, next fire: Date) -> Alarm.Schedule {
        // Once only, with a delayed backup: an exact date, because "the next 7:02" could be today's
        // when the alarm is set just after 7:00 for tomorrow.
        if s.direct, s.days.isEmpty { return .fixed(backupDate(for: fire)) }
        let t = s.systemAlarmTime
        return SystemAlarm.repeating(hour: t.hour, minute: t.minute, days: t.days)
    }
    #endif

    private func cancelSystemAlarm() {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { SystemAlarm.cancel() }
        #endif
    }

    /// The alarm's notification was touched, or its "Listen to the radio" button (iOS 26 and later):
    /// the station starts, however late.
    func ringFromAlarm() {
        guard watch == nil else { return }
        if let last = lastRing, Date().timeIntervalSince(last) < 20 * 60, AudioEngine.shared.isPlaying {
            // Already playing for this alarm. Direct start whose backup alarm rang all the same: that one is over.
            if UserDefaults.standard.double(forKey: "alarm-pending") <= last.timeIntervalSince1970,
               settings.direct, currentOccurrence() == nil { finishRing() }
            return
        }
        ring()
    }

    /// When the app opens: if the alarm time has just passed without ringing, we start the station.
    @discardableResult
    func catchUp() -> Bool {
        let pending = UserDefaults.standard.double(forKey: "alarm-pending")
        guard settings.enabled, pending > 0, let due = lastDue(since: Date(timeIntervalSince1970: pending)) else { return false }
        if Date().timeIntervalSince(due) < 20 * 60 { ringFromAlarm() } else { reschedule() }
        return true
    }

    /// Most recent alarm time between `start` (the pending ring) and now: a repeating alarm may have
    /// rung on several days while Player stayed closed.
    private func lastDue(since start: Date) -> Date? {
        let now = Date()
        guard start <= now else { return nil }
        guard !settings.days.isEmpty else { return start }
        let cal = Calendar.current
        for offset in 0...7 {
            guard let day = cal.date(byAdding: .day, value: -offset, to: now),
                  let fire = cal.date(bySettingHour: settings.hour, minute: settings.minute, second: 0, of: day),
                  fire <= now, fire >= start else { continue }
            if settings.days.contains(cal.component(.weekday, from: fire)) { return fire }
        }
        return start
    }

    private func ring() {
        lastRing = Date()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: Self.allNotificationIDs)
        let engine = AudioEngine.shared
        engine.stations = StationStore.shared.loaded().stations
        let started = station
        // The sleep timer must not cut the radio while the backup alarm depends on it.
        if settings.direct { engine.sleep(after: nil) }
        if let s = started {
            engine.play(s)
            if settings.gradual { engine.rampVolume(over: 90) }
        }
        if settings.direct, let due = currentOccurrence() {
            // The backup alarm is still to come: it stays in place until the radio has proved itself.
            // Without any station, it simply rings.
            if let s = started { watchRadio(s, until: Self.backupDate(for: due)) }
            return
        }
        finishRing()
    }

    /// The alarm did its job: switched off if it was for once only, otherwise ready for the next day.
    private func finishRing() {
        UserDefaults.standard.removeObject(forKey: "alarm-pending")
        if settings.days.isEmpty { settings.enabled = false } else { reschedule() }
    }

    // MARK: Direct start

    private static func backupDate(for due: Date) -> Date {
        due.addingTimeInterval(Double(AlarmSettings.backupDelay) * 60)
    }

    /// The alarm time that has just come and whose backup has not rung yet.
    private func currentOccurrence(at now: Date = Date()) -> Date? {
        let pending = UserDefaults.standard.double(forKey: "alarm-pending")
        guard settings.enabled, pending > 0, let due = lastDue(since: Date(timeIntervalSince1970: pending)),
              now < Self.backupDate(for: due) else { return nil }
        return due
    }

    /// The Shortcuts automation has just run. Outside the alarm time (day not chosen, alarm switched off,
    /// automation set to another time), nothing starts. Returns once the radio is heard, or after a while:
    /// iOS can suspend Player as soon as the action ends if nothing is playing.
    func ringFromAutomation() async {
        let now = Date()
        lastAutomation = now
        UserDefaults.standard.set(now, forKey: "alarm-automation-last")
        guard settings.direct, watch != nil || currentOccurrence() != nil else { return }
        ringFromAlarm()
        for _ in 0..<40 where !AudioEngine.shared.isHeard {
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    /// Follows the radio until just before the backup alarm. It is cancelled only if the radio is really heard
    /// at that time, or if the person stopped it. In every other case (no network, broken stream, call,
    /// volume too low, Player suspended or closed), nothing is touched and the alarm rings.
    private func watchRadio(_ station: Station, until backup: Date) {
        watch?.cancel()
        watch = Task {
            let engine = AudioEngine.shared
            let decision = backup.addingTimeInterval(-15)
            var heardSince: Date?
            var lastTry = Date()
            var stoppedByPerson = false
            while Date() < decision {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                if engine.isHeard {
                    if heardSince == nil { heardSince = Date() }
                    continue
                }
                heardSince = nil
                if !engine.isPlaying, !engine.stoppedOnItsOwn { stoppedByPerson = true; break }
                // Wi-Fi may need a moment to come back in the morning: another try every 15 seconds.
                if engine.errorMessage != nil, Date().timeIntervalSince(lastTry) > 15 {
                    lastTry = Date()
                    engine.play(station)
                }
            }
            let heard = heardSince.map { Date().timeIntervalSince($0) >= 10 } ?? false
            // Player was suspended in the meantime: too late, the backup alarm is ringing or about to.
            guard Date() < backup.addingTimeInterval(-5), stoppedByPerson || (heard && Self.isLoudEnough),
                  await self.skipBackup() else {
                if !Task.isCancelled { self.watch = nil }
                return
            }
            // The repeating alarm only comes back once today's time has passed, otherwise it would ring today.
            try? await Task.sleep(nanoseconds: UInt64(max(0, backup.timeIntervalSinceNow + 5) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self.finishRing()
        }
    }

    /// The radio follows the iPhone's volume, unlike the system alarm: almost muted, or in wired
    /// headphones left plugged in, it would wake nobody.
    private static var isLoudEnough: Bool {
        let session = AVAudioSession.sharedInstance()
        return session.outputVolume >= 0.2 && !session.currentRoute.outputs.contains { $0.portType == .headphones }
    }

    /// Cancels today's backup alarm, without ever leaving the following days without one.
    private func skipBackup() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let next = settings.days.isEmpty ? nil : nextDate().map(Self.backupDate(for:))
            return await SystemAlarm.skip(to: next)
        }
        #endif
        return false
    }

    /// AlarmKit is available (iOS 26 and later): it asks for its own permission when the alarm is scheduled.
    static var usesSystemAlarm: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    private func requestNotifications() {
        NotificationPermission.request([.alert, .sound])
    }

    /// "demain à 7:00", "lundi à 6:45".
    var nextFireText: String? {
        guard let d = nextFire else { return nil }
        let cal = Calendar.current
        let time = d.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(d) { return String(localized: "aujourd'hui à \(time)") }
        if cal.isDateInTomorrow(d) { return String(localized: "demain à \(time)") }
        let f = DateFormatter()
        f.locale = Locale.app
        f.dateFormat = "EEEE"
        return String(localized: "\(f.string(from: d)) à \(time)")
    }
}

#if canImport(AlarmKit)
/// The alarm as scheduled with AlarmKit (iOS 26 and later).
@available(iOS 26.0, *)
enum SystemAlarm {
    struct Metadata: AlarmMetadata {}

    /// Cancels every alarm Player scheduled: Player only ever keeps one.
    static func cancel(except kept: UUID? = nil) {
        let manager = AlarmManager.shared
        for alarm in (try? manager.alarms) ?? [] where alarm.id != kept {
            try? manager.cancel(id: alarm.id)
        }
    }

    /// Replaces the alarms by a single one at `date` (none if nil). The new alarm is scheduled first:
    /// if that fails, the current ones stay in place.
    static func skip(to date: Date?) async -> Bool {
        guard let date else { cancel(); return true }
        let id = UUID()
        guard await schedule(.fixed(date), id: id) else { return false }
        guard !Task.isCancelled else { return false }
        cancel(except: id)
        return true
    }

    /// Every chosen day at the same time, or the next time it comes if no day is chosen.
    static func repeating(hour: Int, minute: Int, days: Set<Int>) -> Alarm.Schedule {
        // AlarmSettings.days: 1 = Sunday … 7 = Saturday.
        let all: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        let weekdays = days.sorted().compactMap { (1...7).contains($0) ? all[$0 - 1] : nil }
        return .relative(.init(
            time: .init(hour: hour, minute: minute),
            repeats: weekdays.isEmpty ? .never : .weekly(weekdays)))
    }

    /// Schedules the alarm. Returns false if the person refused alarms for Player.
    static func schedule(_ schedule: Alarm.Schedule, id: UUID = UUID()) async -> Bool {
        let manager = AlarmManager.shared
        if manager.authorizationState == .notDetermined {
            _ = try? await manager.requestAuthorization()
        }
        guard manager.authorizationState == .authorized else { return false }

        let stop = AlarmButton(text: "Arrêter", textColor: .white, systemImageName: "stop.circle")
        let listen = AlarmButton(text: "Écouter la radio", textColor: .white, systemImageName: "dot.radiowaves.left.and.right")
        let alert = AlarmPresentation.Alert(title: "⏰ Réveil Player", stopButton: stop,
                                            secondaryButton: listen, secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes<Metadata>(presentation: AlarmPresentation(alert: alert),
                                                   metadata: Metadata(), tintColor: .accentColor)
        let configuration = AlarmManager.AlarmConfiguration<Metadata>(
            countdownDuration: nil, schedule: schedule, attributes: attributes,
            stopIntent: nil, secondaryIntent: WakeUpRadioIntent())
        do {
            _ = try await manager.schedule(id: id, configuration: configuration)
            // The settings changed while scheduling: `cancel()` already ran for the new ones,
            // so this outdated alarm must not stay behind.
            if Task.isCancelled { try? manager.cancel(id: id) }
            return true
        } catch {
            return false
        }
    }
}

/// "Listen to the radio" button of the alarm: opens Player and starts the alarm's station.
@available(iOS 26.0, *)
struct WakeUpRadioIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Écouter la radio du réveil"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AlarmClock.shared.ringFromAlarm()
        return .result()
    }
}
#endif

/// Action for a "Time of Day" automation of the Shortcuts app: starts the alarm's station in the background.
/// iOS launches Player for it, even closed; there is no need to stay awake during the night.
struct StartAlarmRadioIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Lancer la radio du réveil"
    static let description = IntentDescription("À utiliser dans une automatisation à l'heure de ton réveil Player : ta radio démarre toute seule.")

    @MainActor
    func perform() async throws -> some IntentResult {
        // Option switched off but automation still there: the system alarm rings alone, as chosen.
        // Checked before `AlarmClock.shared`, which would start the station when created at the alarm time.
        guard AlarmSettings.saved().direct else { return .result() }
        await AlarmClock.shared.ringFromAutomation()
        return .result()
    }
}

/// Plays a silent sound in a loop so that iOS keeps Player awake (scheduled radio recordings only,
/// in builds made from source: radio recording is not part of App Store builds).
@MainActor
final class SilenceKeeper {
    private var player: AVAudioPlayer?

    /// Whether the silence should be playing: `stop()` can come before the audio session is active.
    private var wanted = false

    func start() {
        guard player?.isPlaying != true else { return }
        if player == nil {
            player = try? AVAudioPlayer(data: Self.silentWAV())
            player?.numberOfLoops = -1
            player?.volume = 0
        }
        wanted = true
        Task {
            await AudioSessionActivator.activate()
            guard self.wanted else { return }
            self.player?.play()
        }
    }

    func stop() {
        wanted = false
        player?.stop()
    }

    /// One second of silence in WAV format (8 kHz, mono, 16 bits).
    private static func silentWAV() -> Data {
        let rate: UInt32 = 8000, samples: UInt32 = 8000
        let dataSize = samples * 2
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        d.append(Data(count: Int(dataSize)))
        return d
    }
}

// MARK: Alarm screen

struct AlarmView: View {
    @ObservedObject private var alarm = AlarmClock.shared
    @EnvironmentObject private var store: StationStore
    @Environment(\.dismiss) private var dismiss

    /// Initials of the days, Monday to Sunday (1 = Sunday), in the app's language.
    private static let weekdays: [(Int, String)] = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale.app
        let s = cal.veryShortStandaloneWeekdaySymbols
        return [2, 3, 4, 5, 6, 7, 1].map { ($0, s[$0 - 1]) }
    }()

    private var time: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: alarm.settings.hour, minute: alarm.settings.minute, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            alarm.settings.hour = c.hour ?? 7
            alarm.settings.minute = c.minute ?? 0
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $alarm.settings.enabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Réveil en musique").font(.headline)
                            if let next = alarm.nextFireText { Text("Prochain réveil \(next)").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    DatePicker("Heure", selection: time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                } footer: {
                    if AlarmClock.usesSystemAlarm, alarm.settings.direct {
                        Text("Ta radio démarre à l'heure prévue. Si elle ne se lance pas, le réveil sonne \(AlarmSettings.backupDelay) minutes plus tard, même si Player est fermé.")
                    } else if AlarmClock.usesSystemAlarm {
                        Text("Le réveil sonne à l'heure prévue, même si Player est fermé. Touche « Écouter la radio » pour lancer ta radio.")
                    } else {
                        NotificationHint(reason: "En activant le réveil, Player te demandera d'afficher des notifications : une alerte sonne à l'heure prévue, touche-la pour lancer ta radio.")
                    }
                }
                Section {
                    HStack(spacing: 6) {
                        ForEach(Self.weekdays, id: \.0) { item in
                            let day = item.0
                            let on = alarm.settings.days.contains(day)
                            Button {
                                if on { alarm.settings.days.remove(day) } else { alarm.settings.days.insert(day) }
                            } label: {
                                Text(item.1).font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(on ? Color.accentColor : Color(.tertiarySystemFill), in: Circle())
                                    .foregroundStyle(on ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Répéter")
                } footer: {
                    Text(alarm.settings.days.isEmpty ? "Aucun jour choisi : le réveil sonnera une seule fois." : "")
                }
                Section("Radio") {
                    Picker("Radio", selection: Binding(get: { alarm.station?.url ?? "" }, set: { alarm.settings.stationURL = $0 })) {
                        if !store.favoriteStations.isEmpty {
                            Section("Favoris") {
                                ForEach(store.favoriteStations) { Text($0.cleanTitle).tag($0.url) }
                            }
                        }
                        Section("Toutes mes radios") {
                            ForEach(store.stations) { Text($0.cleanTitle).tag($0.url) }
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Toggle("Volume progressif", isOn: $alarm.settings.gradual)
                }
                if AlarmClock.usesSystemAlarm { directSection }
                Section {
                    if alarm.settings.direct {
                        Label("Si le volume de ton iPhone est presque à zéro ou si un casque filaire est branché, le réveil sonne aussi.", systemImage: "bell.badge")
                    } else {
                        Label("Laisse Player ouvert ou en arrière‑plan, sans le fermer depuis le sélecteur d'apps, et branche ton iPhone pour la nuit.", systemImage: "info.circle")
                        Label("Si iOS ferme quand même Player, une notification sonne à l'heure prévue : touche‑la pour lancer la radio.", systemImage: "bell.badge")
                    }
                    Label("Le volume du réveil suit celui de ton iPhone : vérifie‑le avant de dormir.", systemImage: "speaker.wave.2")
                } header: {
                    Text("Bon à savoir")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .navigationTitle("Réveil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
    /// Direct start: the switch, then the automation to create once in the Shortcuts app
    /// (iOS does not let an app create it).
    private var directSection: some View {
        Section {
            Toggle("Démarrer directement la radio", isOn: $alarm.settings.direct)
            if alarm.settings.direct {
                if #available(iOS 27.0, *) {
                    Text("1. Dans Raccourcis, crée un raccourci avec l'action « Lancer la radio du réveil » de Player.")
                    Text("2. Touche Modifier, puis Automatisation, et choisis l'heure de la journée : la même heure que ton réveil, tous les jours.")
                    Text("3. Dans les informations du raccourci, ouvre Confidentialité et autorise l'exécution quand l'iPhone est verrouillé.")
                } else {
                    Text("1. Dans Raccourcis, onglet Automatisation, ajoute une automatisation « Heure de la journée » : la même heure que ton réveil, tous les jours.")
                    Text("2. Choisis l'exécution immédiate, sans demander de confirmation.")
                    Text("3. Ajoute l'action « Lancer la radio du réveil » de Player.")
                }
                if let url = URL(string: "shortcuts://") {
                    Link(destination: url) { Label("Ouvrir Raccourcis", systemImage: "arrow.up.forward.app") }
                }
                if let last = alarm.lastAutomation {
                    Text("Dernière exécution de l'automatisation : \(last.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale.app)))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("L'automatisation n'a encore jamais été exécutée.").foregroundStyle(.secondary)
                }
            }
        } footer: {
            if alarm.settings.direct {
                Text("À faire une seule fois : iOS ne laisse pas Player créer l'automatisation. Si tu changes l'heure du réveil, change‑la aussi dans Raccourcis. Les jours sans réveil, l'automatisation ne lance rien.")
            } else {
                Text("Ta radio te réveille sans rien toucher, grâce à une automatisation de l'app Raccourcis. La sonnerie reste en secours.")
            }
        }
    }
}
