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
