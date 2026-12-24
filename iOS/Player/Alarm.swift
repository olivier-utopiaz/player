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
    /// The station starts by itself at the set time, because Player stays awake until then (`KeepAwake`).
    /// The system alarm then only rings if the radio did not start.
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
    /// The radio is heard: the backup alarm is moved this many minutes after the set time, in case it drops out.
    static let secondBackupDelay = 7

    /// The alarm time that has just come (less than `backupDelay` minutes ago), in local time.
    func justDue(at now: Date, calendar cal: Calendar = .current) -> Date? {
        // Yesterday too, for an alarm just before midnight.
        for offset in [0, -1] {
            guard let day = cal.date(byAdding: .day, value: offset, to: now),
                  let due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  due <= now, now < due.addingTimeInterval(Double(Self.backupDelay) * 60) else { continue }
            if days.isEmpty || days.contains(cal.component(.weekday, from: due)) { return due }
        }
        return nil
    }

    /// Next alarm time after `date`.
    func next(after date: Date, calendar cal: Calendar = .current) -> Date? {
        for offset in 0...7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: date),
                  let fire = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  fire > date else { continue }
            if days.isEmpty || days.contains(cal.component(.weekday, from: fire)) { return fire }
        }
        return nil
    }

    /// What the system has to ring.
    func plan(at now: Date, calendar cal: Calendar = .current) -> AlarmPlan {
        guard direct else { return AlarmPlan(hour: hour, minute: minute, days: days, repeats: !days.isEmpty) }
        let delay = Double(Self.backupDelay) * 60
        let total = hour * 60 + minute + Self.backupDelay
        // Just before midnight, the backup falls on the following day.
        var plan = AlarmPlan(hour: total / 60 % 24, minute: total % 60,
                             days: total < 24 * 60 ? days : Set(days.map { $0 % 7 + 1 }), repeats: !days.isEmpty)
        // Today's radio has already started: "every Monday at 7:02" would still ring today.
        // This weekday gets exact dates instead, for the next weeks; the other days keep repeating.
        // The weekly repetition comes back the next time the alarm is registered.
        guard let due = justDue(at: now, calendar: cal) else { return plan }
        if days.isEmpty {
            plan.once = false
            if let fire = next(after: now, calendar: cal) { plan.dates = [fire.addingTimeInterval(delay)] }
        } else {
            plan.days.remove(cal.component(.weekday, from: due.addingTimeInterval(delay)))
            plan.dates = (1...3).compactMap { cal.date(byAdding: .day, value: 7 * $0, to: due)?.addingTimeInterval(delay) }
        }
        return plan
    }
}

/// What the system rings on its own: a time, repeated on some days or for once, plus exact dates.
struct AlarmPlan: Equatable {
    var hour: Int
    var minute: Int
    /// 1 = Sunday … 7 = Saturday.
    var days: Set<Int>
    /// Without repetition: the next time this time comes.
    var once: Bool
    var dates: [Date] = []

    init(hour: Int, minute: Int, days: Set<Int>, repeats: Bool) {
        self.hour = hour
        self.minute = minute
        self.days = days
        once = !repeats
    }
}

/// Music alarm.
/// iOS does not let an app start a stream by itself while it is suspended. So:
/// - on iOS 26 and later, AlarmKit rings at the set time, even when Player is closed, with a
///   "Listen to the radio" button that opens Player and starts the station;
/// - on iOS 17 to 25, a local notification rings at the set time and starts the station when touched.
/// In both cases, if Player happens to be running at that time, it starts the station itself
/// (on iOS 26, this also stops the system alarm).
/// With the "start the radio directly" option (iOS 26 and later, off by default), Player stays awake in the background
/// with a silent sound as long as the alarm is on, and starts the station itself. The screen and the notes for
/// App Review say so: guideline 2.5.4 leaves room for interpretation, hence an option and not the default.
/// The system alarm is scheduled two minutes later. Once the radio is really heard, it is moved five minutes further
/// in case the radio drops out, then cancelled. If Player is suspended or closed in the meantime, it rings.
@MainActor
final class AlarmClock: ObservableObject {
    static let shared = AlarmClock()

    @Published var settings: AlarmSettings {
        didSet {
            guard settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "alarm") }
            if settings.enabled, !oldValue.enabled, !Self.usesSystemAlarm { requestNotifications() }
            updateKeepAwake()
            // Direct start in progress: another station or volume does not change the alarm that is under way.
            if watch != nil, settings.enabled == oldValue.enabled, settings.hour == oldValue.hour,
               settings.minute == oldValue.minute, settings.days == oldValue.days, settings.direct == oldValue.direct { return }
            reschedule()
        }
    }
    @Published private(set) var nextFire: Date?

    private var task: Task<Void, Never>?
    /// Direct start: makes sure the radio is heard before the backup alarm is cancelled.
    private var watch: Task<Void, Never>?
    /// Direct start: keeps Player awake until the alarm.
    private let keepAwake = KeepAwake()
    /// Last registration of the alarm with the system. Each one waits for the previous one.
    private var scheduling: Task<Bool, Never>?
    /// Last time the radio of the alarm was really heard.
    private var lastHeard = Date.distantPast
    /// Player was launched in the background by the "Stop" button of the alarm: the station must not start as it does
    /// when the person opens Player.
    static var launchedInBackground = false
    /// Player was launched by CarPlay: the person is in the car, and an alarm that rang a moment ago is over.
    static var launchedByCar = false
    /// Identifier of the one-time notification; repeating ones add the weekday ("player-alarm-2").
    nonisolated static let notificationID = "player-alarm"
    private static var allNotificationIDs: [String] { [notificationID] + (1...7).map { "\(notificationID)-\($0)" } + (0...3).map { "\(notificationID)-date-\($0)" } }
    /// Last time the alarm started the station, so that two ways of ringing (Player opening,
    /// the alarm's button, the notification) do not start it twice.
    private var lastRing: Date?

    private init() {
        settings = AlarmSettings.saved()
        // Opened by the backup notification? We ring first, otherwise we schedule.
        let now = Date()
        if Self.launchedInBackground, settings.enabled,
           settings.justDue(at: now) != nil || unfinishedAlarm().map({ now.timeIntervalSince($0) < 20 * 60 }) ?? false {
            // `stopFromAlarm` decides.
        } else if Self.launchedByCar, unfinishedAlarm() != nil {
            finishRing()
        } else if !catchUp() {
            reschedule()
        }
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.rescheduleIfTimeZoneChanged() }
        }
        updateKeepAwake()
    }

    private func updateKeepAwake() {
        if settings.enabled, settings.direct, Self.usesSystemAlarm { keepAwake.start() } else { keepAwake.stop() }
    }

    var station: Station? {
        let list = StationStore.shared.loaded().stations
        return list.first { $0.url == settings.stationURL }
            ?? StationStore.shared.favoriteStations.first ?? list.first
    }

    func reschedule() {
        task?.cancel()
        watch?.cancel()
        watch = nil
        UserDefaults.standard.set(TimeZone.current.identifier, forKey: "alarm-timezone")
        guard settings.enabled, let fire = settings.next(after: Date()) else {
            nextFire = nil
            UserDefaults.standard.removeObject(forKey: "alarm-pending")
            register(nil)
            return
        }
        nextFire = fire
        UserDefaults.standard.set(fire.timeIntervalSince1970, forKey: "alarm-pending")
        register(settings.plan(at: Date()))
        let due = settings.direct && !settings.days.isEmpty ? settings.justDue(at: Date()) : nil
        task = Task {
            if let due {
                // Today's backup time is not over: this weekday only has exact dates (see `plan`).
                // One minute after it, the weekly repetition comes back.
                let end = Self.minutes(AlarmSettings.backupDelay + 1, after: due)
                try? await Task.sleep(nanoseconds: UInt64(max(0, end.timeIntervalSinceNow) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self.register(self.settings.plan(at: Date()), keepingCurrent: true)
            }
            await self.ringWhenRunning(at: fire)
        }
    }

    /// The alarm follows the local time: the next ring is computed again after a trip.
    private func rescheduleIfTimeZoneChanged() {
        guard watch == nil, unfinishedAlarm() == nil, settings.justDue(at: Date()) == nil,
              let known = UserDefaults.standard.string(forKey: "alarm-timezone"), known != TimeZone.current.identifier else { return }
        reschedule()
    }

    /// Gives the plan to the system (nil: nothing to ring). With `keepingCurrent`, a failure leaves
    /// what was registered before in place, and the result is false.
    @discardableResult
    private func register(_ plan: AlarmPlan?, keepingCurrent: Bool = false) -> Task<Bool, Never> {
        let previous = scheduling
        let new = Task {
            // In order: the last plan asked for is the one that stays.
            _ = await previous?.value
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *) {
                if await SystemAlarm.apply(plan, keepingCurrent: keepingCurrent) {
                    self.scheduleNotifications(nil)
                    return true
                }
                if SystemAlarm.isAuthorized, keepingCurrent { return false }
                // Alarms refused in the system settings: fall back to notifications.
                // While the person has not answered yet, iOS ignores them: they are scheduled again after the answer.
                let center = UNUserNotificationCenter.current()
                if plan != nil, await center.notificationSettings().authorizationStatus == .notDetermined {
                    Task {
                        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
                        // The latest plan, in case the alarm changed in the meantime.
                        _ = await self.scheduling?.value
                        await NotificationPermission.shared.refresh()
                        self.scheduleNotifications(self.settings.enabled ? self.settings.plan(at: Date()) : nil)
                    }
                }
            }
            #endif
            self.scheduleNotifications(plan)
            return true
        }
        scheduling = new
        return new
    }

    /// Notifications: one for a one-time alarm, one repeating per day otherwise, so that
    /// the alarm keeps ringing on the following days even if Player stays closed. Touching one opens Player,
    /// which starts the station (`NotificationRouter`, `catchUp`).
    private func scheduleNotifications(_ plan: AlarmPlan?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.allNotificationIDs)
        guard let plan else { return }
        let content = UNMutableNotificationContent()
        content.title = "⏰ Réveil Player".loc
        content.body = String(localized: "Touche ici pour lancer \(station?.cleanTitle ?? "ta radio".loc).")
        content.sound = .default
        func add(_ id: String, _ comps: DateComponents, repeats: Bool) {
            center.add(UNNotificationRequest(identifier: id, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: repeats)))
        }
        if plan.once { add(Self.notificationID, DateComponents(hour: plan.hour, minute: plan.minute), repeats: false) }
        for day in plan.days where (1...7).contains(day) {
            add("\(Self.notificationID)-\(day)", DateComponents(hour: plan.hour, minute: plan.minute, weekday: day), repeats: true)
        }
        for (i, date) in plan.dates.enumerated() {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            add("\(Self.notificationID)-date-\(i)", comps, repeats: false)
        }
    }

    /// If Player is still running at the set time (for example while playing), it starts the station itself.
    private func ringWhenRunning(at fire: Date) async {
        // Several times if needed: the timer and the clock may differ slightly after a whole night.
        while !Task.isCancelled, fire.timeIntervalSinceNow > 0 {
            try? await Task.sleep(nanoseconds: UInt64(max(0, fire.timeIntervalSinceNow + 0.05) * 1_000_000_000))
        }
        // Woken up long after (Player was suspended): `catchUp` decides when the app opens.
        guard !Task.isCancelled else { return }
        guard Date().timeIntervalSince(fire) < 60 else {
            // Direct start: Player may stay awake without being opened, and the next days must follow.
            if settings.direct { finishLater(after: fire) }
            return
        }
        // Already started, for example by opening Player at that very moment.
        if let last = lastRing, last >= fire { return }
        ring()
    }

    /// The alarm's notification was touched, or its "Listen to the radio" button (iOS 26 and later):
    /// the station starts, however late.
    func ringFromAlarm() {
        // Direct start in progress, backup alarm still to come.
        if watch != nil, settings.justDue(at: Date()) != nil { return }
        let sinceRing = lastRing.map { Date().timeIntervalSince($0) } ?? .infinity
        // Already playing for this alarm (or connecting).
        if AudioEngine.shared.isHeard ? sinceRing < 20 * 60 : AudioEngine.shared.isPlaying && sinceRing < 20 {
            if unfinishedAlarm() != nil { finishRing() }
            return
        }
        ring(personAwake: UIApplication.shared.applicationState != .background)
    }

    /// "Stop" on the system alarm of a direct start: the radio may be playing too, unheard (low volume, headphones).
    func stopFromAlarm() async {
        AudioEngine.shared.stop()
        if unfinishedAlarm() != nil { finishRing() }
        // iOS can suspend Player as soon as the action ends.
        _ = await scheduling?.value
    }

    /// When the app opens: if the alarm time has just passed without ringing, we start the station.
    @discardableResult
    func catchUp() -> Bool {
        guard let due = unfinishedAlarm() else {
            rescheduleIfTimeZoneChanged()
            return false
        }
        // Direct start in progress.
        if watch != nil, Date() < Self.minutes(AlarmSettings.secondBackupDelay, after: due) { return true }
        if lastHeard >= due {
            // The radio did start for this alarm, even if the backup rang too: it does not start again.
            finishRing()
        } else if Date().timeIntervalSince(due) < 20 * 60 {
            ringFromAlarm()
        } else {
            // Too late to ring: a one-time alarm is over, it does not come back tomorrow.
            finishRing()
        }
        return true
    }

    /// The person is in the car: an alarm that rang a moment ago must not replace what they play there.
    func carConnected() {
        if watch == nil, unfinishedAlarm() != nil { finishRing() }
    }

    /// The last alarm time, if the alarm is not over yet (see `finishRing`).
    private func unfinishedAlarm() -> Date? {
        let pending = UserDefaults.standard.double(forKey: "alarm-pending")
        guard settings.enabled, pending > 0 else { return nil }
        return lastDue(since: Date(timeIntervalSince1970: pending))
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

    /// `personAwake`: someone opened Player or touched the alarm, so the backup alarm is no longer needed.
    private func ring(personAwake: Bool = false) {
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
        if settings.direct, !personAwake, let due = settings.justDue(at: lastRing ?? Date()) {
            // The backup alarm is still to come: it stays in place until the radio has proved itself.
            // Without any station, it simply rings.
            if let s = started { watchRadio(s, startedAt: due) }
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

    private static func minutes(_ n: Int, after date: Date) -> Date { date.addingTimeInterval(Double(n) * 60) }

    private enum RadioState { case heard, silent, stoppedByPerson }

    /// Follows the radio until just before each backup alarm. The alarm is put off, then cancelled, only if the radio
    /// is really heard at that time, or if the person stopped it. In every other case (no network, broken stream,
    /// call, volume too low, Player suspended or closed), nothing is touched and the alarm rings.
    private func watchRadio(_ station: Station, startedAt due: Date) {
        watch?.cancel()
        watch = Task {
            let first = Self.minutes(AlarmSettings.backupDelay, after: due)
            let second = Self.minutes(AlarmSettings.secondBackupDelay, after: due)
            for backup in [first, second] {
                let state = await self.follow(station, until: backup.addingTimeInterval(-15), headphonesMeanAwake: backup == second)
                guard !Task.isCancelled else { return }
                // Player was suspended in the meantime: too late, the alarm is ringing or about to.
                let inTime = Date() < backup.addingTimeInterval(-5)
                // Volume and output only matter the first time: changed afterwards, they show the person is awake.
                if inTime, state == .stoppedByPerson || (state == .heard && (backup == second || Self.isLoudEnough)) {
                    if state == .heard, backup == first {
                        var plan = self.settings.plan(at: Date())
                        // A one-time alarm has nothing to ring after today.
                        if self.settings.days.isEmpty { plan.dates = []; plan.once = false }
                        plan.dates.append(second)
                        if await self.register(plan, keepingCurrent: true).value { continue }
                    } else {
                        self.watch = nil
                        await self.finishInBackground()
                        return
                    }
                }
                if !Task.isCancelled {
                    self.watch = nil
                    self.finishLater(after: due)
                }
                return
            }
        }
    }

    /// The backup alarm rings. If nobody answers it, Player, still awake, prepares the next day half an hour later.
    private func finishLater(after due: Date) {
        task?.cancel()
        task = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(0, Self.minutes(30, after: due).timeIntervalSinceNow) * 1_000_000_000))
            guard !Task.isCancelled, self.unfinishedAlarm() != nil else { return }
            self.finishRing()
        }
    }

    /// Once the radio is stopped, iOS suspends Player within seconds: this asks for the time to register the next alarm.
    private func finishInBackground() async {
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask {
            app.endBackgroundTask(id)
            id = .invalid
        }
        finishRing()
        _ = await scheduling?.value
        if id != .invalid { app.endBackgroundTask(id) }
    }

    private func follow(_ station: Station, until end: Date, headphonesMeanAwake: Bool) async -> RadioState {
        let engine = AudioEngine.shared
        var heardSince: Date?
        var lastTry = Date()
        var lastSound = Date.distantPast
        while Date() < end {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return .silent }
            // Something else was chosen in Player: the person is awake, and the alarm's station must not come back.
            // A station that does not answer can be replaced by another one of the same style: nobody chose that.
            if (engine.replacedStation ?? engine.current?.station)?.url != station.url { return .stoppedByPerson }
            if engine.isHeard {
                lastHeard = Date()
                lastSound = lastHeard
                if heardSince == nil { heardSince = lastHeard }
                continue
            }
            heardSince = nil
            if !engine.isPlaying, !engine.stoppedOnItsOwn { return .stoppedByPerson }
            // Already heard on a speaker, then headphones put on and taken off: no restart out loud.
            if headphonesMeanAwake, engine.headphonesUnplugged { return .stoppedByPerson }
            // Wi-Fi may need a moment to come back in the morning: another try every 15 seconds.
            // Not during a call: the radio comes back by itself afterwards.
            // A stream that stalls for more than 20 seconds is also started again. While it connects, the engine does it.
            let stalled = engine.isPlaying && !engine.isStartingRadio && Date().timeIntervalSince(max(lastTry, lastSound)) > 20
            if stalled || (engine.stoppedOnItsOwn && !engine.resumeAfterInterruption && Date().timeIntervalSince(lastTry) > 15) {
                lastTry = Date()
                engine.play(station)
            }
        }
        return heardSince.map { Date().timeIntervalSince($0) >= 10 } ?? false ? .heard : .silent
    }

    /// The radio follows the iPhone's volume and audio output, unlike the system alarm. Almost muted, or in
    /// headphones left connected, it would wake nobody. Bluetooth speakers and earbuds look the same to an app.
    private static var isLoudEnough: Bool {
        let session = AVAudioSession.sharedInstance()
        let speakers: Set<AVAudioSession.Port> = [.builtInSpeaker, .airPlay, .HDMI, .lineOut, .carAudio]
        return session.outputVolume >= 0.2 && session.currentRoute.outputs.contains { speakers.contains($0.portType) }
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

    static var isAuthorized: Bool { AlarmManager.shared.authorizationState == .authorized }

    /// Replaces the alarms with those of the plan (none if nil). The new ones are scheduled before the current ones are
    /// cancelled, so that there is no moment without an alarm. Returns false if they could not be scheduled:
    /// alarms refused for Player, or system error.
    static func apply(_ plan: AlarmPlan?, keepingCurrent: Bool) async -> Bool {
        let manager = AlarmManager.shared
        let current = ((try? manager.alarms) ?? []).map(\.id)
        func cancel(_ ids: [UUID]) { for id in ids { try? manager.cancel(id: id) } }
        guard let plan else { cancel(current); return true }

        if manager.authorizationState == .notDetermined {
            _ = try? await manager.requestAuthorization()
        }
        guard isAuthorized else { return false }
        if await scheduleAll(plan) { cancel(current); return true }
        if keepingCurrent { return false }
        // Another try without the current ones, which may be in the way (limit on the number of alarms).
        cancel(current)
        return await scheduleAll(plan)
    }

    /// All the alarms of the plan, or none.
    private static func scheduleAll(_ plan: AlarmPlan) async -> Bool {
        var done: [UUID] = []
        let direct = AlarmSettings.saved().direct
        for schedule in schedules(for: plan) {
            let id = UUID()
            guard await self.schedule(schedule, id: id, direct: direct) else {
                for id in done { try? AlarmManager.shared.cancel(id: id) }
                return false
            }
            done.append(id)
        }
        return true
    }

    private static func schedules(for plan: AlarmPlan) -> [Alarm.Schedule] {
        // AlarmPlan.days: 1 = Sunday … 7 = Saturday.
        let all: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        let weekdays = plan.days.sorted().compactMap { (1...7).contains($0) ? all[$0 - 1] : nil }
        let time = Alarm.Schedule.Relative.Time(hour: plan.hour, minute: plan.minute)
        var list = plan.dates.map { Alarm.Schedule.fixed($0) }
        if !weekdays.isEmpty { list.append(.relative(.init(time: time, repeats: .weekly(weekdays)))) }
        if plan.once { list.append(.relative(.init(time: time, repeats: .never))) }
        return list
    }

    private static func schedule(_ schedule: Alarm.Schedule, id: UUID, direct: Bool) async -> Bool {
        let stop = AlarmButton(text: "Arrêter", textColor: .white, systemImageName: "stop.circle")
        let listen = AlarmButton(text: "Écouter la radio", textColor: .white, systemImageName: "dot.radiowaves.left.and.right")
        let alert = AlarmPresentation.Alert(title: "⏰ Réveil Player", stopButton: stop,
                                            secondaryButton: listen, secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes<Metadata>(presentation: AlarmPresentation(alert: alert),
                                                   metadata: Metadata(), tintColor: .accentColor)
        let configuration = AlarmManager.AlarmConfiguration<Metadata>(
            countdownDuration: nil, schedule: schedule, attributes: attributes,
            stopIntent: direct ? StopAlarmRadioIntent() : nil, secondaryIntent: WakeUpRadioIntent())
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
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

/// "Stop" button of the backup alarm of a direct start: also stops the radio, without opening Player.
@available(iOS 26.0, *)
struct StopAlarmRadioIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Arrêter le réveil"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AlarmClock.launchedInBackground = true
        await AlarmClock.shared.stopFromAlarm()
        return .result()
    }
}
#endif

/// Direct start of the alarm: keeps Player awake in the background with a silent sound, next to other apps' audio.
@MainActor
final class KeepAwake {
    private let silence = SilenceKeeper()
    private var loop: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard loop == nil else { return }
        let nc = NotificationCenter.default
        observers = [
            nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.recover() }
            },
            // The system's audio service restarted: players created before no longer work.
            nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.silence.discard()
                    await self?.recover()
                }
            },
        ]
        loop = Task {
            while !Task.isCancelled {
                await self.check()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        silence.stop()
    }

    /// Makes sure the silence is playing. It never takes the audio session for itself: other apps keep their audio
    /// and the lock screen controls. While Player's own playback has the session, the silence just goes along.
    private func check() async {
        let engine = AudioEngine.shared
        // A voice message or Siri has just cut the radio: taking the session back now could prevent iOS from
        // saying when it is over, and the radio would not resume. After a longer one, it resumes when Player is opened.
        if engine.resumeAfterInterruption, Date().timeIntervalSince(engine.interruptedAt) < AudioEngine.interruptionGrace { return }
        guard !silence.isPlaying else { return }
        if !engine.isPlaying { await AudioSessionActivator.share() }
        guard loop != nil else { return }
        silence.resume()
    }

    /// A call or another app has just stopped the silence, or has just finished: iOS suspends Player within seconds
    /// if nothing plays, so this asks for a little time and tries again.
    private func recover() async {
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask {
            app.endBackgroundTask(id)
            id = .invalid
        }
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard loop != nil else { break }
            await check()
            if silence.isPlaying { break }
        }
        if id != .invalid { app.endBackgroundTask(id) }
    }
}

/// Plays a silent sound in a loop so that iOS keeps Player awake: direct start of the alarm (`KeepAwake`), and scheduled
/// radio recordings, only in builds made from source (radio recording is not part of App Store builds).
@MainActor
final class SilenceKeeper {
    private var player: AVAudioPlayer?

    /// Whether the silence should be playing: `stop()` can come before the audio session is active.
    private var wanted = false

    var isPlaying: Bool { player?.isPlaying == true }

    private func prepare() {
        guard player == nil else { return }
        player = try? AVAudioPlayer(data: Self.silentWAV())
        player?.numberOfLoops = -1
        player?.volume = 0
    }

    /// Plays right away: the audio session is already active.
    func resume() {
        prepare()
        wanted = true
        // A player that refuses to start is replaced at the next try.
        if !isPlaying, player?.play() != true { discard() }
    }

    func discard() {
        player?.stop()
        player = nil
    }

    func start() {
        guard player?.isPlaying != true else { return }
        prepare()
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
                        Label("Si le volume de ton iPhone est presque à zéro, ou si le son part vers un casque ou un appareil Bluetooth, le réveil sonne aussi.", systemImage: "bell.badge")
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

    /// Direct start: the switch, and what it involves.
    private var directSection: some View {
        Section {
            Toggle("Démarrer directement la radio", isOn: $alarm.settings.direct)
        } footer: {
            if alarm.settings.direct {
                Text("Tant que le réveil est activé, Player joue un son muet pour rester actif en arrière‑plan. Laisse‑le ouvert, sans le fermer depuis le sélecteur d'apps, et branche ton iPhone pour la nuit : la batterie se vide un peu plus vite. Si l'iPhone redémarre, ouvre Player une fois.")
            } else {
                Text("Ta radio te réveille sans rien toucher, avec la sonnerie en secours. Player doit rester ouvert en arrière‑plan, et la batterie se vide un peu plus vite.")
            }
        }
    }
}
