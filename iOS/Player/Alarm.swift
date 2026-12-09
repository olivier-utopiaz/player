import AVFoundation
import Combine
import SwiftUI
import UserNotifications

/// Alarm settings: time, days, station, gradual volume.
struct AlarmSettings: Codable, Equatable {
    var enabled = false
    var hour = 7
    var minute = 0
    /// Days of the week (1 = Sunday … 7 = Saturday). Empty: only once.
    var days: Set<Int> = [2, 3, 4, 5, 6]
    var stationURL: String?
    var gradual = true
}

/// Music alarm.
/// iOS does not let an app start a stream at a set time while it is asleep: as long as the alarm is set,
/// Player stays awake in the background thanks to a silent sound, then starts the station on time.
/// If iOS closes Player anyway, a notification rings at the scheduled time.
@MainActor
final class AlarmClock: ObservableObject {
    static let shared = AlarmClock()

    @Published var settings: AlarmSettings {
        didSet {
            guard settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "alarm") }
            if settings.enabled, !oldValue.enabled { requestNotifications() }
            reschedule()
        }
    }
    @Published private(set) var nextFire: Date?

    private var task: Task<Void, Never>?
    private var cancellable: AnyCancellable?
    private let keeper = SilenceKeeper()
    private static let notificationID = "player-alarm"

    private init() {
        if let data = UserDefaults.standard.data(forKey: "alarm"),
           let s = try? JSONDecoder().decode(AlarmSettings.self, from: data) {
            settings = s
        } else {
            settings = AlarmSettings()
        }
        cancellable = AudioEngine.shared.$isPlaying
            .removeDuplicates()
            .sink { [weak self] playing in
                Task { @MainActor in self?.updateKeeper(playing: playing) }
            }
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
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        guard settings.enabled, let fire = nextDate() else {
            nextFire = nil
            updateKeeper(playing: AudioEngine.shared.isPlaying)
            return
        }
        nextFire = fire
        UserDefaults.standard.set(fire.timeIntervalSince1970, forKey: "alarm-pending")

        // Backup notification, one minute after the time, in case iOS closed Player.
        let content = UNMutableNotificationContent()
        content.title = "⏰ Réveil Player".loc
        content.body = String(localized: "Touche ici pour lancer \(station?.cleanTitle ?? "ta radio".loc).")
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire.addingTimeInterval(60))
        center.add(UNNotificationRequest(identifier: Self.notificationID, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))

        task = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(0, fire.timeIntervalSinceNow) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self.ring()
        }
        updateKeeper(playing: AudioEngine.shared.isPlaying)
    }

    /// When the app opens: if the alarm time has just passed without ringing, we start the station.
    @discardableResult
    func catchUp() -> Bool {
        let pending = UserDefaults.standard.double(forKey: "alarm-pending")
        guard settings.enabled, pending > 0 else { return false }
        let late = Date().timeIntervalSince1970 - pending
        if late >= 0 && late < 20 * 60 { ring(); return true }
        if late >= 20 * 60 { reschedule(); return true }
        return false
    }

    private func ring() {
        UserDefaults.standard.removeObject(forKey: "alarm-pending")
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        keeper.stop()
        let engine = AudioEngine.shared
        engine.stations = StationStore.shared.loaded().stations
        if let s = station {
            engine.play(s)
            if settings.gradual { engine.rampVolume(over: 90) }
        }
        if settings.days.isEmpty { settings.enabled = false } else { reschedule() }
    }

    private func updateKeeper(playing: Bool) {
        if settings.enabled, nextFire != nil, !playing { keeper.start() } else { keeper.stop() }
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

/// Plays a silent sound in a loop so that iOS keeps Player awake until the alarm.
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
                    NotificationHint(reason: "En activant le réveil, Player te demandera d'afficher des notifications : si iOS ferme l'app pendant la nuit, une alerte sonne à l'heure prévue pour lancer ta radio.")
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
                Section {
                    Label("Laisse Player ouvert ou en arrière‑plan, sans le fermer depuis le sélecteur d'apps, et branche ton iPhone pour la nuit.", systemImage: "info.circle")
                    Label("Si iOS ferme quand même Player, une notification sonne à l'heure prévue : touche‑la pour lancer la radio.", systemImage: "bell.badge")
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
}
