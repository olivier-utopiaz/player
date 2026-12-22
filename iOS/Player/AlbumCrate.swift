import SwiftUI

// The record crate: the covers of your albums stand in a wooden crate and flip under the finger,
// as in a record shop. Choosing one takes the record out of its sleeve and puts it on the turntable.
//
// The room, the crate and the record are rendered pictures (Resources/Crate). The sleeves are drawn
// live between the room and the front board of the crate, with the camera the pictures were rendered with.

/// How the Albums tab shows albums.
enum AlbumDisplay: String {
    case grid, crate

    static let key = "albums-display"
    /// iPhone only for now: the picture of the room is not wide enough for an iPad.
    @MainActor static var crateAvailable: Bool { UIDevice.current.userInterfaceIdiom == .phone }
}

/// What a sleeve needs to know about its album, whatever the source (folders, Plex, Bandcamp).
struct CrateSleeve: Identifiable, Equatable {
    let id: String
    let title: String
    let artist: String

    /// Letter used by the index on the side: the artist's, or the title's when there is no artist.
    var letter: String {
        let name = (artist.isEmpty ? title : artist).trimmingCharacters(in: .whitespaces)
        guard let first = name.folding(options: .diacriticInsensitive, locale: .current).first, first.isLetter else { return "#" }
        return String(first).uppercased()
    }

    /// Order of the records in the crate: names that start with a digit or a sign first, then by artist and title.
    static func precedes(_ a: CrateSleeve, _ b: CrateSleeve) -> Bool {
        let (la, lb) = (a.letter, b.letter)
        if (la == "#") != (lb == "#") { return la == "#" }
        let byArtist = (a.artist.isEmpty ? a.title : a.artist).localizedStandardCompare(b.artist.isEmpty ? b.title : b.artist)
        if byArtist != .orderedSame { return byArtist == .orderedAscending }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}

// MARK: - Scene

/// Geometry shared by the rendered pictures and the live sleeves. Lengths are in points of the picture,
/// which is `size` wide and tall; one sleeve is `side` points wide.
enum CrateScene {
    static let size = CGSize(width: 560, height: 1300)
    /// Middle of the top edge of the front board, where the camera looks.
    static let focus = CGPoint(x: 280, y: 650)
    static let side: CGFloat = 290
    /// The front board: height below `focus`, and frame of its cut-out picture.
    static let boardHeight: CGFloat = 97
    static let board = CGRect(x: 90, y: 620, width: 380, height: 150)
    static let handHole = CGRect(x: 226, y: 662, width: 108, height: 26)
    /// Room taken by the sleeves above `focus`.
    static let stackHeight: CGFloat = 300
    /// Distance on screen between the tops of two sleeves that follow each other.
    static let topGap: CGFloat = 17
    /// Top edge of the front sleeve, above `focus`.
    static let frontTop: CGFloat = 235

    private static let cameraDistance: CGFloat = 1200
    private static let cameraPitch = -30 * CGFloat.pi / 180
    /// Height of the front board, in sleeve widths: the origin of the 3D space is on its top edge.
    private static let boardTop: CGFloat = 0.36

    /// Position of a sleeve: distance behind the front board and height (in sleeve widths), backwards tilt (in degrees).
    struct Pose {
        var depth: CGFloat
        var height: CGFloat
        var lean: CGFloat

        static let lifted = Pose(depth: 0.24, height: 0.2, lean: 29)

        func mixed(with other: Pose, _ t: CGFloat) -> Pose {
            Pose(depth: depth + (other.depth - depth) * t, height: height + (other.height - height) * t, lean: lean + (other.lean - lean) * t)
        }
    }

    /// `offset`: 0 for the front sleeve, positive for those behind it, negative for those already flipped forward.
    static func pose(offset d: CGFloat) -> Pose {
        guard d < 0 else { return Pose(depth: 0.3 + 0.125 * d, height: 0.035, lean: 18 + 1.2 * d) }
        let t = min(1, -d), flipped = max(0, -d - 1)
        // It tilts towards the viewer, then slips down behind the front board.
        return Pose(depth: 0.3 - 0.15 * t - 0.03 * flipped, height: 0.035 - 0.63 * t * t - 0.012 * flipped,
                    lean: 18 - 30 * t - 30 * sin(t * .pi))
    }

    /// Projects a `side` × `side` view, whose top left corner is at the origin, onto the picture.
    static func projection(_ pose: Pose) -> ProjectionTransform {
        var camera = CATransform3DIdentity
        camera.m34 = -1 / cameraDistance
        var m = CATransform3DMakeTranslation(-side / 2, -side, 0)
        m = CATransform3DConcat(m, CATransform3DMakeRotation(pose.lean * .pi / 180, 1, 0, 0))
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(0, -(pose.height - boardTop) * side, -pose.depth * side))
        m = CATransform3DConcat(m, CATransform3DMakeRotation(cameraPitch, 1, 0, 0))
        m = CATransform3DConcat(m, camera)
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(focus.x, focus.y, 0))
        return ProjectionTransform(m)
    }
}

/// Pictures of the crate, read from the app bundle.
@MainActor
private enum CratePicture {
    private static var cache: [String: UIImage] = [:]

    static func uiImage(_ name: String) -> UIImage? {
        if let cached = cache[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp"),
              let picture = UIImage(contentsOfFile: url.path) else { return nil }
        cache[name] = picture
        return picture
    }

    static func image(_ name: String) -> Image { uiImage(name).map { Image(uiImage: $0) } ?? Image(systemName: "photo") }
}

// MARK: - Sleeves

/// Turns a cover into a cardboard sleeve, once: the light of the room and a little wear are painted on it,
/// so nothing has to be blended while the records move.
@MainActor
private enum SleevePrinter {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 48
        return c
    }()
    nonisolated private static let side: CGFloat = 640

    static func key(_ sleeve: CrateSleeve, _ artwork: String?) -> String {
        [artwork ?? "", sleeve.artist, sleeve.title].joined(separator: "\n")
    }

    static func cached(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    /// A cover can be replaced at the same address.
    static func forgetAll() { cache.removeAllObjects() }

    static func print(_ sleeve: CrateSleeve, artwork: String?) async -> UIImage? {
        let key = key(sleeve, artwork)
        if let done = cached(key) { return done }
        var cover: UIImage?
        if let artwork { cover = await Artwork.shared.remote(artwork) }
        guard !Task.isCancelled else { return nil }
        let light = CratePicture.uiImage("crate-light"), wear = CratePicture.uiImage("crate-wear")
        let printed = await Task.detached(priority: .userInitiated) { [cover] in
            draw(cover, sleeve: sleeve, light: light, wear: wear)
        }.value
        cache.setObject(printed, forKey: key as NSString)
        return printed
    }

    nonisolated private static func draw(_ cover: UIImage?, sleeve: CrateSleeve, light: UIImage?, wear: UIImage?) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(size: rect.size, format: format).image { _ in
            if let cover, cover.size.width > 0, cover.size.height > 0 {
                let scale = max(side / cover.size.width, side / cover.size.height)
                let size = CGSize(width: cover.size.width * scale, height: cover.size.height * scale)
                cover.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            } else {
                drawPlain(sleeve, in: rect)
            }
            wear?.draw(in: rect)
            light?.draw(in: rect, blendMode: .multiply, alpha: 1)
        }
    }

    /// No cover: a plain cardboard sleeve with the names written on it.
    nonisolated private static func drawPlain(_ sleeve: CrateSleeve, in rect: CGRect) {
        UIColor(red: 0.80, green: 0.68, blue: 0.51, alpha: 1).setFill()
        UIRectFill(rect)
        let ink = UIColor(red: 0.23, green: 0.14, blue: 0.08, alpha: 1)
        let title = [NSAttributedString.Key.font: UIFont.systemFont(ofSize: 58, weight: .heavy), .foregroundColor: ink]
        let artist = [NSAttributedString.Key.font: UIFont.systemFont(ofSize: 34, weight: .medium), .foregroundColor: ink]
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        (sleeve.artist as NSString).draw(with: CGRect(x: 40, y: 36, width: side - 80, height: 46), options: options, attributes: artist, context: nil)
        (sleeve.title as NSString).draw(with: CGRect(x: 40, y: 92, width: side - 80, height: 230), options: options, attributes: title, context: nil)
    }
}

private struct SleeveView: View {
    let sleeve: CrateSleeve
    let artwork: String?
    /// See `CrateScene.pose(offset:)`.
    let offset: CGFloat
    @State private var picture: UIImage?

    var body: some View {
        let key = SleevePrinter.key(sleeve, artwork)
        ZStack {
            if let picture = picture ?? SleevePrinter.cached(key) {
                Image(uiImage: picture).resizable()
            } else {
                Color(red: 0.42, green: 0.35, blue: 0.26)
            }
            // The sleeve in front hides the light from the one behind.
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Self.dark.opacity(0.8), location: 0.13), .init(color: Self.dark, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(min(1, max(0, offset * 1.4)))
            Self.dark.opacity(offset > 0 ? min(0.6, offset * 0.075) : min(0.35, -offset * 0.35))
            // A reflection crosses the cover while it flips.
            if offset < 0, offset > -1 {
                LinearGradient(colors: [.clear, Color(red: 1, green: 0.89, blue: 0.72).opacity(0.28), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(sin(-Double(offset) * .pi))
            }
        }
        .frame(width: CrateScene.side, height: CrateScene.side)
        .overlay(alignment: .top) { Color(red: 1, green: 0.93, blue: 0.82).opacity(0.5).frame(height: 1) }
        .task(id: key) {
            // The previous picture stays until the new one is ready.
            if let printed = await SleevePrinter.print(sleeve, artwork: artwork) { picture = printed }
        }
    }

    private static let dark = Color(red: 0.04, green: 0.016, blue: 0.008)
}

// MARK: - Motion

/// Position in the crate, moved by the finger then by a spring. A display link rather than a SwiftUI animation:
/// the finger can catch the records in mid-flight.
@MainActor
final class CrateMotion: ObservableObject {
    /// Index of the front sleeve; between two whole numbers, a sleeve is flipping.
    @Published private(set) var position: Double = 0
    private(set) var target = 0
    private var velocity = 0.0
    private var dragStart: Double?
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval?
    /// Number of sleeves flipped at most on the way to a distant one: beyond that, the crate jumps.
    private static let longestRide = 6.0

    var isDragging: Bool { dragStart != nil }

    func place(at index: Int) {
        stop()
        dragStart = nil
        target = index
        position = Double(index)
    }

    /// Albums were added or removed before the front one: same record in front, without disturbing the finger or the spring.
    func shift(by sleeves: Int, count: Int) {
        target = min(max(0, target + sleeves), max(0, count - 1))
        dragStart = dragStart.map { $0 + Double(sleeves) }
        if sleeves != 0 { position += Double(sleeves) }
    }

    func drag(by sleeves: Double, count: Int) {
        if dragStart == nil { stop(); dragStart = position }
        guard let dragStart, count > 0 else { return }
        let p = dragStart + sleeves, last = Double(count - 1)
        // Past the ends, the crate resists.
        position = p < 0 ? p * 0.3 : p > last ? last + (p - last) * 0.3 : p
    }

    /// End of a drag; `speed` in sleeves per second.
    func release(speed: Double, count: Int, animated: Bool) {
        guard dragStart != nil else { return }
        dragStart = nil
        velocity = speed
        go(to: Int((position + speed * 0.16).rounded()), count: count, animated: animated, keepingSpeed: true)
    }

    func go(to index: Int, count: Int, animated: Bool, keepingSpeed: Bool = false) {
        target = min(max(0, index), max(0, count - 1))
        if !keepingSpeed { velocity = 0 }
        guard animated else { place(at: target); return }
        let distance = Double(target) - position
        if abs(distance) > Self.longestRide { position = Double(target) - (distance > 0 ? Self.longestRide : -Self.longestRide) }
        guard link == nil else { return }
        lastTime = nil
        let l = CADisplayLink(target: LinkTarget { [weak self] in self?.step($0) }, selector: #selector(LinkTarget.tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
        velocity = 0
    }

    private func step(_ time: CFTimeInterval) {
        let elapsed = min(0.05, time - (lastTime ?? time))
        lastTime = time
        var p = position
        for _ in 0..<4 {
            velocity += ((Double(target) - p) * 170 - velocity * 24) * elapsed / 4
            p += velocity * elapsed / 4
        }
        if elapsed > 0, abs(Double(target) - p) < 0.001, abs(velocity) < 0.01 {
            stop()
            p = Double(target)
        }
        position = p
    }

    /// A display link keeps its target alive: this one only holds a weak link to the motion.
    private final class LinkTarget: NSObject {
        private let action: @MainActor (CFTimeInterval) -> Void
        init(_ action: @escaping @MainActor (CFTimeInterval) -> Void) { self.action = action }
        // The link runs on the main run loop.
        @objc func tick(_ link: CADisplayLink) { MainActor.assumeIsolated { action(link.timestamp) } }
    }
}

// MARK: - Crate

/// The albums of one source in the crate. `artwork` and `tracks` are asked only for the albums they are needed for.
struct AlbumCrate<Album: Identifiable & Hashable>: View where Album.ID == String {
    let albums: [Album]
    let sleeve: (Album) -> CrateSleeve
    let artwork: (Album) -> String?
    let tracks: (Album) async -> [MediaItem]

    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var motion = CrateMotion()
    @State private var records: [Record] = []
    @State private var letters: [Letter] = []
    /// The album being taken out of the crate.
    @State private var chosen: String?
    @State private var choice: Task<Void, Never>?
    /// The record is out, its tracks are still on their way: a tap gives up.
    @State private var waiting = false
    @State private var lift: CGFloat = 0
    @State private var slide: CGFloat = 0
    @State private var onScreen = false
    @State private var covers = CoverMemo()
    @State private var unavailable = false
    @GestureState private var touching = false

    private struct Record: Identifiable {
        let album: Album
        let sleeve: CrateSleeve
        var id: String { sleeve.id }
    }

    private struct Letter: Identifiable {
        let id: String
        let index: Int
    }

    /// Building the address of a cover can read the keychain (Plex, Subsonic): once per album, not at each frame.
    private final class CoverMemo { var urls: [String: String] = [:] }

    private func cover(_ r: Record) -> String? {
        if let known = covers.urls[r.id] { return known }
        let url = artwork(r.album)
        covers.urls[r.id] = url
        return url
    }

    private var front: Int { min(max(0, Int(motion.position.rounded())), max(0, records.count - 1)) }

    var body: some View {
        GeometryReader { geo in
            let layout = Layout(geo)
            ZStack(alignment: .topLeading) {
                scene
                    .scaleEffect(layout.scale, anchor: .topLeading)
                    .offset(x: layout.origin.x, y: layout.origin.y)
                    // The sleeves and the pictures react through the layer below.
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                touchLayer(layout)
                if !records.isEmpty {
                    titleRow
                        .padding(.horizontal, 20)
                        .frame(width: geo.size.width)
                        .offset(y: layout.titleTop)
                    if letters.count > 1 {
                        LetterRail(letters: letters.map(\.id), current: records[front].sleeve.letter) { i in
                            motion.go(to: letters[i].index, count: records.count, animated: !reduceMotion)
                        }
                        .frame(width: LetterRail.width, height: min(CGFloat(letters.count) * 22, max(0, layout.titleTop - 100)))
                        .offset(x: geo.size.width - LetterRail.width - 6, y: 14)
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.selection, trigger: front)
        .sensoryFeedback(.impact, trigger: chosen) { _, new in new != nil }
        .onChange(of: albums, initial: true) { _, _ in fill() }
        .onChange(of: touching) { _, now in
            // The system took the touch away (call, Control Center…): the records settle.
            if !now, motion.isDragging { motion.release(speed: 0, count: records.count, animated: !reduceMotion) }
        }
        .onAppear {
            onScreen = true
            // Back from the album page, where the cover may have been changed.
            covers = CoverMemo()
            SleevePrinter.forgetAll()
        }
        .onDisappear {
            onScreen = false
            if waiting { choice?.cancel() }
            motion.place(at: motion.target)
        }
        .alert("Morceaux indisponibles", isPresented: $unavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Player n'a pas pu lire les morceaux de cet album. Vérifie ta connexion, puis réessaie.")
        }
    }

    /// Where the scene goes: as large as the screen allows, the crate just above the title.
    private struct Layout {
        let scale: CGFloat
        let origin: CGPoint
        let titleTop: CGFloat
        let focusY: CGFloat

        init(_ geo: GeometryProxy) {
            let w = geo.size.width, h = geo.size.height, title: CGFloat = 78
            let full = CrateScene.stackHeight + CrateScene.boardHeight
            scale = max(w / CrateScene.size.width, min(w / 390, (h - title - 12) / full))
            // The picture must reach the top of the screen, behind the navigation bar.
            let above = geo.frame(in: .global).minY
            focusY = min(h - title - CrateScene.boardHeight * scale, CrateScene.focus.y * scale - above)
            origin = CGPoint(x: w / 2 - CrateScene.focus.x * scale, y: focusY - CrateScene.focus.y * scale)
            titleTop = focusY + CrateScene.boardHeight * scale + 12
        }
    }

    // MARK: Scene

    private var scene: some View {
        ZStack(alignment: .topLeading) {
            CratePicture.image("crate-room").resizable().frame(width: CrateScene.size.width, height: CrateScene.size.height)
            sleeves
            Color(red: 0.05, green: 0.024, blue: 0.012).opacity(0.88)
                .frame(width: CrateScene.handHole.width, height: CrateScene.handHole.height)
                .offset(x: CrateScene.handHole.minX, y: CrateScene.handHole.minY)
            CratePicture.image("crate-front").resizable()
                .frame(width: CrateScene.board.width, height: CrateScene.board.height)
                .offset(x: CrateScene.board.minX, y: CrateScene.board.minY)
            // Keeps the texts readable at the top and at the bottom of the screen.
            LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.35), location: 0.16),
                                   .init(color: .clear, location: 0.3), .init(color: .clear, location: 0.58),
                                   .init(color: .black.opacity(0.5), location: 0.72), .init(color: .black.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(width: CrateScene.size.width, height: CrateScene.size.height, alignment: .topLeading)
    }

    private var sleeves: some View {
        let position = motion.position
        // Records further back are hidden by the others, and those flipped long ago by the front board.
        let first = max(0, Int((position - 3.5).rounded(.up))), last = min(records.count - 1, Int((position + 6.8).rounded(.down)))
        return ZStack(alignment: .topLeading) {
            if first <= last {
                // From the back to the front, each sleeve over the one behind it.
                ForEach((first...last).reversed().map { (index: $0, record: records[$0]) }, id: \.record.id) { index, r in
                    let offset = CGFloat(Double(index) - position)
                    let raised = r.id == chosen
                    let pose = CrateScene.pose(offset: offset).mixed(with: .lifted, raised ? lift : 0)
                    if raised {
                        RecordDisc(size: CrateScene.side * 0.94) { SleeveLabel(artwork: cover(r)) }
                            .frame(width: CrateScene.side, height: CrateScene.side)
                            .offset(y: -CrateScene.side * slide)
                            .projectionEffect(CrateScene.projection(pose))
                    }
                    SleeveView(sleeve: r.sleeve, artwork: cover(r), offset: offset)
                        .projectionEffect(CrateScene.projection(pose))
                }
            }
        }
        .frame(width: CrateScene.size.width, height: CrateScene.size.height, alignment: .topLeading)
        // What slips behind the front board must not come out below it.
        .mask(alignment: .top) { Rectangle().frame(height: CrateScene.focus.y + CrateScene.boardHeight / 2) }
    }

    // MARK: Touch

    private func touchLayer(_ layout: Layout) -> some View {
        let sleeveHeight = CrateScene.side * layout.scale * 0.42
        return Color.clear
            .contentShape(Rectangle())
            .onTapGesture { point in tapped(at: (layout.focusY - point.y) / layout.scale) }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { v in
                        guard chosen == nil else { return }
                        motion.drag(by: v.translation.height / sleeveHeight, count: records.count)
                    }
                    .onEnded { v in
                        motion.release(speed: v.velocity.height / sleeveHeight, count: records.count, animated: !reduceMotion)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Bac à vinyles")
            .accessibilityValue(records.isEmpty ? Text("Aucun album trouvé.") : Text(verbatim: records[front].sleeve.title + ", " + subtitle))
            .accessibilityHint("Touche deux fois pour poser le disque sur la platine")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { choose() }
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: motion.go(to: motion.target + 1, count: records.count, animated: false)
                case .decrement: motion.go(to: motion.target - 1, count: records.count, animated: false)
                @unknown default: break
                }
            }
    }

    /// `height`: above the top edge of the front board, in points of the picture.
    private func tapped(at height: CGFloat) {
        if waiting { choice?.cancel(); return }
        guard !records.isEmpty, chosen == nil, height > -CrateScene.boardHeight else { return }
        if height <= CrateScene.frontTop {
            choose()
        } else if height < CrateScene.stackHeight + 20 {
            // On the top of a record further back: it comes to the front.
            let steps = min(6, Int(((height - CrateScene.frontTop) / CrateScene.topGap).rounded(.up)))
            motion.go(to: front + steps, count: records.count, animated: !reduceMotion)
        }
    }

    // MARK: Title

    private var subtitle: String {
        let s = records[front].sleeve
        let place = String(localized: "\(front + 1) sur \(records.count)")
        return s.artist.isEmpty ? place : s.artist + " · " + place
    }

    private var titleRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(records[front].sleeve.title).font(.title3.bold()).lineLimit(1)
                Text(subtitle).font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            if waiting { ProgressView() }
            NavigationLink(value: records[front].album) {
                Image(systemName: "list.bullet").font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Voir les morceaux")
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 4)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    // MARK: Actions

    /// Puts the albums in order in the crate, and keeps the same one in front when the list changes.
    private func fill() {
        let place = front, current = records.isEmpty ? nil : records[place].id
        covers = CoverMemo()
        records = albums.map { Record(album: $0, sleeve: sleeve($0)) }.sorted { CrateSleeve.precedes($0.sleeve, $1.sleeve) }
        var seen: Set<String> = []
        letters = records.enumerated().compactMap { i, r in
            seen.insert(r.sleeve.letter).inserted ? Letter(id: r.sleeve.letter, index: i) : nil
        }
        if let kept = current.flatMap({ id in records.firstIndex { $0.id == id } }) {
            motion.shift(by: kept - place, count: records.count)
        } else {
            motion.place(at: min(place, max(0, records.count - 1)))
        }
    }

    /// Takes the front record out of its sleeve, then hands it over to the full player, which puts it on the turntable.
    private func choose() {
        if waiting { choice?.cancel(); return }
        guard chosen == nil, records.indices.contains(front) else { return }
        let record = records[front], request = engine.playRequests
        motion.go(to: front, count: records.count, animated: !reduceMotion)
        chosen = record.id
        choice = Task {
            async let loading = tracks(record.album)
            if !reduceMotion {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { lift = 1 }
                try? await Task.sleep(for: .milliseconds(180))
                withAnimation(.easeOut(duration: 0.45)) { slide = 0.5 }
                try? await Task.sleep(for: .milliseconds(430))
            }
            waiting = true
            let items = await loading
            waiting = false
            // Given up, or something else was started meanwhile: the record goes back without a word.
            let wanted = onScreen && !Task.isCancelled && engine.playRequests == request
            guard wanted, !items.isEmpty else {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { lift = 0; slide = 0 }
                // On its own: a cancelled task does not sleep.
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    chosen = nil
                    unavailable = wanted
                }
                return
            }
            // The record leaves by the top of the screen while the player opens.
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.4)) { slide = 2.2 }
            engine.playOnTurntable(items, landing: !reduceMotion)
            AppRouter.shared.openPlayer()
            // Back in the crate once the player hides it.
            try? await Task.sleep(for: .milliseconds(900))
            lift = 0; slide = 0
            chosen = nil
        }
    }
}

/// The cover as the round label of a record.
private struct SleeveLabel: View {
    let artwork: String?

    var body: some View {
        GeometryReader { geo in
            CoverImage(url: artwork, size: geo.size.width, corner: geo.size.width / 2, placeholder: "opticaldisc")
        }
    }
}

/// Letters on the side, like the dividers of a record shop: slide a finger along them to go straight to an artist.
private struct LetterRail: View {
    let letters: [String]
    let current: String
    let select: (Int) -> Void
    /// The letter under the finger. Resets by itself, even when the system takes the touch away.
    @GestureState private var touched: Int?

    /// Width of the strip; the finger may land a little beside it.
    static let width: CGFloat = 44
    private static let card = Color(red: 0.95, green: 0.88, blue: 0.74)
    private static let ink = Color(red: 0.23, green: 0.14, blue: 0.08)

    var body: some View {
        GeometryReader { geo in
            let row = geo.size.height / CGFloat(max(1, letters.count))
            let marker = min(22, row + 3)
            let shown = touched.map { letters[min($0, letters.count - 1)] } ?? current
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { l in
                    Text(l).font(.system(size: min(14, row * 0.75), weight: .bold, design: .rounded))
                        .foregroundStyle(l == shown ? Self.ink : .white)
                        .background {
                            if l == shown { Circle().fill(Self.card).frame(width: marker, height: marker) }
                        }
                        // Exactly one row each: the finger is matched to the letters by their height.
                        .frame(height: row)
                }
            }
            .frame(width: 26)
            .padding(.vertical, 6)
            .background(.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
            .padding(.vertical, -6)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touched) { v, touched, _ in
                        touched = min(letters.count - 1, max(0, Int(v.location.y / max(1, row))))
                    }
            )
            .onChange(of: touched) { _, letter in if let letter { select(letter) } }
            .overlay(alignment: .topTrailing) {
                if let touched {
                    divider(shown)
                        .offset(x: -Self.width - 8, y: (CGFloat(touched) + 0.5) * row - 32)
                        .allowsHitTesting(false)
                }
            }
        }
        // VoiceOver goes through the crate itself, which is adjustable.
        .accessibilityHidden(true)
    }

    /// The chosen letter in large, beside the finger that hides it, on a cardboard divider.
    private func divider(_ letter: String) -> some View {
        Text(letter).font(.system(size: 36, weight: .heavy, design: .rounded))
            .foregroundStyle(Self.ink)
            .frame(width: 64, height: 64)
            .background(Self.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
    }
}

// MARK: - Record

/// A record seen from above. Its reflections are part of the picture and stay still: only the label turns.
struct RecordDisc<Label: View>: View {
    let size: CGFloat
    var angle: Angle = .zero
    @ViewBuilder let label: Label

    var body: some View {
        ZStack {
            CratePicture.image("record").resizable()
            label
                .frame(width: size * 0.34, height: size * 0.34)
                .clipShape(Circle())
                .rotationEffect(angle)
            Circle().fill(RadialGradient(colors: [Color(white: 0.95), Color(white: 0.5)], center: .center, startRadius: 0, endRadius: size * 0.012))
                .frame(width: size * 0.024, height: size * 0.024)
        }
        .frame(width: size, height: size)
    }
}

/// The walnut table under the turntable, behind the full player.
struct TurntableDesk: View {
    var body: some View {
        // The picture fills whatever it is given, without widening it.
        Color.clear
            .overlay { CratePicture.image("crate-desk").resizable().scaledToFill() }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black.opacity(0.6), location: 0.8), .init(color: .black.opacity(0.75), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
    }
}
