import SwiftUI

/// Choix de l'arrêt programmé, réutilisé dans les menus.
struct SleepTimerMenuItems: View {
    @ObservedObject private var sleep = SleepTimer.shared

    var body: some View {
        ForEach(SleepTimer.choices, id: \.self) { m in
            Button(m >= 60 ? (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)") : "\(m) minutes") { sleep.start(minutes: m) }
        }
        Button("À la fin du morceau ou de l'épisode") { sleep.startEndOfTrack() }
        if sleep.isActive {
            Divider()
            Button("Annuler l'arrêt programmé (\(sleep.label))") { sleep.cancel() }
        }
    }
}

/// Bouton lune de la barre de lecture, avec le temps restant.
struct SleepTimerButton: View {
    @ObservedObject private var sleep = SleepTimer.shared
    var size: CGFloat = 13

    var body: some View {
        Menu {
            Section("Arrêt programmé") { SleepTimerMenuItems() }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: sleep.isActive ? "moon.zzz.fill" : "moon.zzz")
                if sleep.isActive { Text(sleep.label).font(.system(size: 10.5, weight: .semibold).monospacedDigit()) }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(sleep.isActive ? Theme.accent : .secondary)
        .help(sleep.isActive ? "Arrêt programmé : \(sleep.label)" : "Arrêt programmé")
    }
}

struct AlarmButton: View {
    @ObservedObject private var alarm = AlarmClock.shared
    @EnvironmentObject private var ui: UIState
    var size: CGFloat = 13

    var body: some View {
        IconButton(symbol: alarm.config.enabled ? "alarm.fill" : "alarm", size: size,
                   help: alarm.summary, active: alarm.config.enabled) { ui.sheet = .alarm }
    }
}

/// Réglage du réveil en musique.
struct AlarmView: View {
    @ObservedObject private var alarm = AlarmClock.shared
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    private let dayOrder = [2, 3, 4, 5, 6, 7, 1]
    // Initiales et noms des jours (1 = dimanche), dans la langue de l'app.
    private let dayNames: [Int: String] = Dictionary(uniqueKeysWithValues: weekdaySymbols(\.veryShortStandaloneWeekdaySymbols))
    private let dayFull: [Int: String] = Dictionary(uniqueKeysWithValues: weekdaySymbols(\.standaloneWeekdaySymbols))

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "alarm.fill").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.gradient))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Réveil en musique").font(.title2.bold())
                    Text(alarm.summary).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Activé", isOn: $alarm.config.enabled).toggleStyle(.switch).labelsHidden()
            }
            .padding(22)

            Form {
                DatePicker("Heure", selection: time, displayedComponents: .hourAndMinute)
                LabeledContent("Jours") {
                    HStack(spacing: 6) {
                        ForEach(dayOrder, id: \.self) { d in
                            let on = alarm.config.days.contains(d)
                            Button {
                                if on { alarm.config.days.remove(d) } else { alarm.config.days.insert(d) }
                            } label: {
                                Text(dayNames[d] ?? "")
                                    .font(.system(size: 12, weight: .bold))
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(on ? Theme.accent : Color.primary.opacity(0.08)))
                                    .foregroundStyle(on ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .help(dayFull[d] ?? "")
                        }
                    }
                }
                if alarm.config.days.isEmpty {
                    Text("Aucun jour choisi : le réveil sonnera une seule fois.").font(.caption).foregroundStyle(.secondary)
                }
                Picker("Radio", selection: $alarm.config.stationURL) {
                    Text("Mon premier favori").tag("")
                    let favs = store.stations.filter { settings.isFavorite($0) }
                    if !favs.isEmpty {
                        Section("Favoris") { ForEach(favs) { Text($0.cleanTitle).tag($0.url) } }
                    }
                    Section("Toutes les radios") { ForEach(store.stations) { Text($0.cleanTitle).tag($0.url) } }
                }
                LabeledContent("Volume") {
                    HStack {
                        Slider(value: $alarm.config.volume, in: 0.1...1)
                        Text("\(Int(alarm.config.volume * 100)) %").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                Toggle("Volume progressif (monte en 90 secondes)", isOn: $alarm.config.gradual)
                Toggle("Empêcher la mise en veille automatique du Mac", isOn: $alarm.config.keepAwake)
                Text("Le Mac doit rester allumé, couvercle ouvert pour un portable. Player doit être ouvert (il peut rester dans la barre des menus).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)

            HStack {
                Button { alarm.ring() } label: { Label("Tester maintenant", systemImage: "play.fill") }
                Spacer()
                Button("OK") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22).padding(.bottom, 18)
        }
        .frame(width: 540, height: 640)
    }

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: alarm.config.hour, minute: alarm.config.minute, second: 0, of: Date()) ?? Date() },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                alarm.config.hour = c.hour ?? 7
                alarm.config.minute = c.minute ?? 30
            })
    }
}

/// Jours de la semaine (1 = dimanche … 7 = samedi), dans la langue de l'app.
private func weekdaySymbols(_ list: KeyPath<Calendar, [String]>) -> [(Int, String)] {
    var cal = Calendar(identifier: .gregorian)
    cal.locale = Locale.app
    return cal[keyPath: list].enumerated().map { ($0.offset + 1, $0.element) }
}
