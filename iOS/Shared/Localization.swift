import Foundation

// Traduction de l'interface : le texte français sert de clé, et la traduction anglaise
// est dans Localization/en.lproj/Localizable.strings (même fichier pour Mac, iPhone et iPad).
// Les textes écrits directement dans Text("…"), Button("…"), Label("…")… sont traduits
// tout seuls par SwiftUI. Pour un texte passé dans une variable, on utilise `.loc` ;
// pour un texte avec des valeurs, String(localized: "Lien invalide pour \(titre).").
extension String {
    /// Ce texte dans la langue de l'app (ou tel quel s'il n'a pas de traduction).
    var loc: String { Bundle.main.localizedString(forKey: self, value: nil, table: nil) }
}

extension Locale {
    /// Réglages régionaux pour les dates et les nombres, accordés à la langue de l'app :
    /// ceux du système s'ils sont dans la même langue, sinon français ou anglais par défaut.
    static var app: Locale {
        let lang = Bundle.main.preferredLocalizations.first ?? "fr"
        if Locale.current.language.languageCode?.identifier == lang { return .current }
        return Locale(identifier: lang == "en" ? "en_US" : "fr_FR")
    }
}

/// Langue de l'interface choisie dans les Réglages de Player : celle du système, ou forcée
/// en français ou en anglais (utile à un francophone dont le système est en anglais).
/// Elle s'applique au prochain lancement de Player.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, fr, en
    var id: String { rawValue }

    /// Nom affiché dans le choix : « Français » et « English » restent dans leur propre langue.
    var label: String {
        switch self {
        case .system: return "Langue du système".loc
        case .fr: return "Français"
        case .en: return "English"
        }
    }

    /// Choix enregistré (le réglage « AppleLanguages » propre à Player).
    static var saved: AppLanguage {
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        guard let first = (domain?["AppleLanguages"] as? [String])?.first else { return .system }
        return first.hasPrefix("en") ? .en : first.hasPrefix("fr") ? .fr : .system
    }

    static func save(_ language: AppLanguage) {
        if language == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages") }
    }

    /// Langue utilisée en ce moment par l'interface.
    static var running: AppLanguage { Bundle.main.preferredLocalizations.first == "en" ? .en : .fr }
}
