import SwiftUI

/// "Copyright and use" notice: Player only plays public streams and the user's own files.
/// Same file on the Mac (Sources/Player/Views) and on iPhone and iPad (iOS/Player).
struct CopyrightNotice: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                #if os(macOS)
                Text("Droits d'auteur et utilisation").font(.title2.weight(.semibold))
                #endif
                Text("Player est un lecteur audio. Il ne diffuse, n'héberge et ne redistribue aucun contenu : les radios et les podcasts sont lus directement depuis les flux publics mis en ligne par leurs éditeurs, et les albums lus sont ceux que tu possèdes déjà, sur ton appareil ou sur tes propres serveurs.")
                Text("Tu es seul responsable des fichiers que tu écoutes avec Player et de leur origine. L'éditeur de Player n'a aucun moyen de vérifier ces fichiers et ne peut être tenu responsable de la lecture de contenus obtenus de manière illicite, comme des albums piratés.")
                Text("Les droits d'auteur et droits voisins liés aux programmes écoutés relèvent de leurs éditeurs : ce sont les stations de radio et les créateurs de podcasts qui gèrent les autorisations nécessaires à leur diffusion (pour la musique, notamment auprès de la SACEM). Les noms, logos et marques des stations et des podcasts appartiennent à leurs titulaires respectifs et sont affichés uniquement pour identifier les sources ; leur présence dans Player n'implique aucun partenariat officiel.")
                Text("Player ne contourne aucune protection technique ni restriction géographique : si une source n'est pas disponible dans ton pays ou requiert une autorisation, elle reste inaccessible.")
                // Radio recording is not part of App Store builds: Release builds of the iOS app define APP_STORE
                // in iOS/project.yml (added with the App Store preparation, PR #31). Other builds show this paragraph.
                #if !APP_STORE
                Text("La fonction d'enregistrement de la radio est destinée à un usage strictement personnel, dans le cadre de l'exception de copie privée prévue par le Code de la propriété intellectuelle (article L.122-5), à partir d'une source licite. Les enregistrements ne doivent être ni partagés, ni mis en ligne, ni diffusés publiquement.")
                #endif
                Text("Player ne collecte aucune donnée personnelle : pas de compte, pas de publicité, pas de pistage. Tes écoutes restent sur ton appareil.")
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        #if os(iOS)
        .navigationTitle("Droits d'auteur et utilisation")
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
