import AVKit
import MediaPlayer
import SwiftUI

/// Logo d'une station, ou ses initiales sur un dégradé quand il n'y en a pas.
struct StationLogo: View {
    let station: Station
    var size: CGFloat = 48
    var corner: CGFloat { size * 0.2 }
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Self.tint(for: station.title), Self.tint(for: station.title).opacity(0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(station.initials)
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.primary.opacity(0.08)))
        .task(id: station.image) { image = await Artwork.shared.image(for: station) }
    }

    /// Couleur stable tirée du nom.
    static func tint(for name: String) -> Color {
        let palette: [Color] = [.pink, .orange, .purple, .indigo, .teal, .red, .blue, .mint]
        let n = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[n % palette.count]
    }
}

/// Bouton AirPlay du système (enceintes, Apple TV, HomePod).
struct AirPlayButton: UIViewRepresentable {
    var tint: UIColor = .label

    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.prioritizesVideoDevices = false
        v.tintColor = tint
        v.activeTintColor = .systemPink
        return v
    }

    func updateUIView(_ v: AVRoutePickerView, context: Context) { v.tintColor = tint }
}

/// Volume du système, comme dans Musique.
struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.tintColor = .white
        return v
    }

    func updateUIView(_ v: MPVolumeView, context: Context) {}
}

/// Pochette de ce qui joue : titre en cours, sinon logo de la radio ou pochette de l'album.
struct NowPlayingArt: View {
    @EnvironmentObject private var engine: AudioEngine
    var size: CGFloat
    var corner: CGFloat

    var body: some View {
        if let cover = engine.cover {
            Image(uiImage: cover).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        } else if let s = engine.station {
            StationLogo(station: s, size: size)
        } else {
            CoverImage(url: engine.current?.artworkURL, size: size, corner: corner)
        }
    }
}

/// Barre de lecture en bas de l'écran.
struct MiniPlayer: View {
    @EnvironmentObject private var engine: AudioEngine
    @Binding var showPlayer: Bool

    private var playIcon: String {
        if engine.isPlaying { return engine.isLive ? "stop.fill" : "pause.fill" }
        return "play.fill"
    }

    var body: some View {
        if let c = engine.current {
            HStack(spacing: 12) {
                NowPlayingArt(size: 44, corner: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.track?.title ?? c.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(engine.track.map { "\($0.artist) · \(c.title)" } ?? (engine.program ?? c.subtitle))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { engine.togglePlay() } label: {
                    Group {
                        if engine.isLoading { ProgressView() }
                        else { Image(systemName: playIcon).font(.title2) }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Écouter")
                Button { c.kind == .episode ? engine.skip(30) : engine.next() } label: {
                    Image(systemName: c.kind == .episode ? "goforward.30" : "forward.fill").font(.title3).frame(width: 36, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.kind == .episode ? "Avancer de 30 secondes" : "Suivant")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.horizontal, 10).padding(.bottom, 6)
            .contentShape(Rectangle())
            .onTapGesture { showPlayer = true }
        }
    }
}
