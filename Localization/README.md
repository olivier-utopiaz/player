# Traductions de Player

Player suit la langue du système : **français** si le Mac, l'iPhone ou l'iPad est en français,
**anglais** sinon. Les deux versions (Mac et iPhone/iPad) partagent les mêmes fichiers :

- `en.lproj/Localizable.strings` : la traduction anglaise. La clé est le texte français tel qu'il est
  écrit dans le code, la valeur est le texte anglais.
- `fr.lproj/Localizable.strings` : les mêmes clés, avec le texte français en valeur. Il sert de
  référence et évite que macOS ou iOS retombe sur l'anglais quand un texte manque.
- `en.lproj/AppShortcuts.strings` et `fr.lproj/AppShortcuts.strings` : les phrases Siri (iPhone, iPad).
- Les textes d'Info.plist (autorisations) sont à part : `Resources/<langue>.lproj/InfoPlist.strings`
  pour le Mac, `iOS/Player/<langue>.lproj/InfoPlist.strings` pour l'iPhone et l'iPad.

## Écrire un nouveau texte dans le code

- Texte écrit directement dans `Text("…")`, `Button("…")`, `Label("…", systemImage:)`, `Toggle`,
  `Section`, `.help("…")`, `.navigationTitle("…")`… : rien à faire dans le code, SwiftUI le traduit.
- Texte rangé dans une variable `String` puis affiché (paramètre d'un composant, valeur renvoyée par
  une fonction, message d'erreur, titre de notification) : écrire `"Mon texte".loc`.
- Texte avec des valeurs : `String(localized: "Lien invalide pour \(titre).")`. La clé devient
  `Lien invalide pour %@.` (`%@` pour un texte, `%lld` pour un nombre entier).
- Ne pas traduire ce qui est enregistré (noms de catégories, valeurs `rawValue`, clés de réglages) :
  traduire seulement au moment de l'affichage, avec `.loc`.
- Dates et nombres affichés : `Locale.app` plutôt que `Locale(identifier: "fr_FR")`.

## Ajouter la traduction

Ajouter une ligne dans les deux fichiers `Localizable.strings` :

```
/* en.lproj */
"Lien invalide pour %@." = "Invalid link for %@.";
/* fr.lproj */
"Lien invalide pour %@." = "Lien invalide pour %@.";
```

Quand l'ordre des valeurs change en anglais, numéroter : `"%1$@ by %2$@"`.
Un texte sans traduction s'affiche en français : rien ne casse, il reste juste à le traduire.
