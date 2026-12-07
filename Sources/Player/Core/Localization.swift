import Foundation

// Interface translation: the French text is the key, and the English translation
// is in Localization/en.lproj/Localizable.strings (same file for Mac, iPhone and iPad).
// Texts written directly in Text("…"), Button("…"), Label("…")… are translated
// automatically by SwiftUI. For a text passed in a variable, use `.loc`;
// for a text with values, String(localized: "Lien invalide pour \(titre).").
extension String {
    /// This text in the app's language (or as is if it has no translation).
    var loc: String { Bundle.main.localizedString(forKey: self, value: nil, table: nil) }
}

extension Locale {
    /// Regional settings for dates and numbers, matched to the app's language:
    /// the system's if they are in the same language, otherwise French or English by default.
    static var app: Locale {
        let lang = Bundle.main.preferredLocalizations.first ?? "fr"
        if Locale.current.language.languageCode?.identifier == lang { return .current }
        return Locale(identifier: lang == "en" ? "en_US" : "fr_FR")
    }
}

/// Interface language chosen in Player's Settings: the system's, or forced
/// to French or English (useful for a French speaker whose system is in English).
/// It applies the next time Player is launched.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, fr, en
    var id: String { rawValue }

    /// Name shown in the picker: "Français" and "English" stay in their own language.
    var label: String {
        switch self {
        case .system: return "Langue du système".loc
        case .fr: return "Français"
        case .en: return "English"
        }
    }

    /// Saved choice (Player's own "AppleLanguages" setting).
    static var saved: AppLanguage {
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        guard let first = (domain?["AppleLanguages"] as? [String])?.first else { return .system }
        return first.hasPrefix("en") ? .en : first.hasPrefix("fr") ? .fr : .system
    }

    static func save(_ language: AppLanguage) {
        if language == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages") }
    }

    /// Language currently used by the interface.
    static var running: AppLanguage { Bundle.main.preferredLocalizations.first == "en" ? .en : .fr }
}
