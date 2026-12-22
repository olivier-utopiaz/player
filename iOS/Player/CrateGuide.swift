import SwiftUI

// What makes the record crate known: an invitation above the grid of albums, then a guide the first time it opens.

/// Invitation above the grid, until the crate has been opened or the invitation closed.
struct CrateInvitation: View {
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    RecordDisc(size: 48) { Color.accentColor }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nouveau : le bac à vinyles").font(.subheadline.weight(.semibold))
                        Text("Feuillette tes albums comme chez un disquaire.").font(.footnote).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: close) {
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fermer")
        }
        .padding(.leading, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

/// How to use the crate: shown over it the first time, then from its "?" button.
struct CrateGuide: View {
    let close: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
                .accessibilityHidden(true)
            // Scrolls only when the text is too large for the screen.
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }
            }
            .padding(20)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear { titleFocused = true }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Ton bac à vinyles").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            row("hand.draw.fill", "Feuillette", "Glisse un doigt de haut en bas sur les pochettes, ou de bas en haut.")
            row("textformat", "Saute à un artiste", "Fais glisser ton doigt sur les lettres, à droite.")
            row("opticaldisc.fill", "Écoute un disque", "Touche la pochette de devant : le disque se pose sur la platine.")
            row("list.bullet", "Choisis un morceau", "Touche la liste, à côté du titre de l'album.")
            row("square.grid.2x2.fill", "Reviens à la grille", "Touche « Grille », en haut à droite.")
            Button(action: close) {
                Text("Commencer").font(.headline).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(22)
        .frame(maxWidth: 380)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func row(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.accentColor)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
