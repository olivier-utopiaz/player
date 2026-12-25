import CarPlay
import Combine
import SwiftUI

// CarPlay: four tabs of short lists (favorites, radio stations, podcasts, albums) and the system Now Playing screen.
// Everything goes through the same stores and the same AudioEngine as the iPhone screens.
//
// The road comes first: no search, no keyboard, and 12 lines on a screen, which is what iOS itself
// allows in a moving car. What is not there is asked to Siri, or chosen before leaving:
// a large library is cut into short lists, by letter.

/// One line of a car list.
struct CarRow {
    /// Identifier of the media played by this line, or a name for the lines that open a list.
    var id: String
    var title: String
    var detail: String?
    var art: CarArt?
    /// Opens another list instead of playing something.
    var opens = false
    /// Part of the episode already played.
    var progress: Double?
    /// The media played belongs to this line.
    var playing = false
    /// CarPlay shows a spinner on the line until it returns.
    var action: @MainActor () async -> Void

    /// The list is only sent again to the car when this changes. The rest is updated on the line itself.
    var signature: [String] { [id, title, art?.key ?? ""] }
}

/// A group of lines.
struct CarSection {
    var title: String?
    var rows: [CarRow]
}

/// Picture of a line: a logo or a cover, drawn at the size of the car screen.
enum CarArt {
    case station(Station)
    case cover(String?, symbol: String)
    /// Cover of a server album. Its address holds the credentials, read from the keychain: only asked for when drawing.
    case album(key: String, url: @MainActor () -> String?)

    @MainActor var source: String? {
        switch self {
        case .station(let s): return s.image.isEmpty ? nil : s.image
        case .cover(let url, _): return url
        case .album(_, let url): return url()
        }
    }

    var key: String {
        switch self {
        case .station(let s): return "station " + s.image + " " + s.title
        case .cover(let url, let symbol): return symbol + " " + (url ?? "")
        case .album(let key, _): return "album " + key
        }
    }
}

/// Draws and keeps the pictures of the lines.
@MainActor
final class CarArtwork {
    private let cache = NSCache<NSString, UIImage>()
    private let size = CPListItem.maximumImageSize
    private let scale: CGFloat

    init(scale: CGFloat) {
        self.scale = max(scale, 1)
        cache.countLimit = 400
    }

    func ready(_ art: CarArt) -> UIImage? { cache.object(forKey: art.key as NSString) }

    /// The logo or cover, once downloaded. Nil when there is none: the line keeps its placeholder.
    func load(_ art: CarArt) async -> UIImage? {
        if let done = ready(art) { return done }
        guard let source = art.source, let image = await Artwork.shared.remote(source) else { return nil }
        let drawn = draw { rect in
            UIColor.white.setFill()
            UIRectFill(rect)
            let ratio = max(rect.width / max(image.size.width, 1), rect.height / max(image.size.height, 1))
            let fitted = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            image.draw(in: CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2,
                                  width: fitted.width, height: fitted.height))
        }
        cache.setObject(drawn, forKey: art.key as NSString)
        return drawn
    }

    /// Shown while the picture loads: the station's initials, or a symbol.
    func placeholder(_ art: CarArt) -> UIImage {
        draw { rect in
            switch art {
            case .station(let s):
                UIColor(StationLogo.tint(for: s.title)).setFill()
                UIRectFill(rect)
                let text = NSAttributedString(string: s.initials, attributes: [
                    .font: UIFont.systemFont(ofSize: rect.height * 0.36, weight: .bold), .foregroundColor: UIColor.white
                ])
                let t = text.size()
                text.draw(at: CGPoint(x: rect.midX - t.width / 2, y: rect.midY - t.height / 2))
            case .cover, .album:
                var symbol = "opticaldisc"
                if case .cover(_, let own) = art { symbol = own }
                UIColor.systemGray.setFill()
                UIRectFill(rect)
                let config = UIImage.SymbolConfiguration(pointSize: rect.height * 0.4)
                guard let icon = UIImage(systemName: symbol, withConfiguration: config)?
                    .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
                icon.draw(at: CGPoint(x: rect.midX - icon.size.width / 2, y: rect.midY - icon.size.height / 2))
            }
        }
    }

    private func draw(_ content: (CGRect) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let rect = CGRect(origin: .zero, size: size)
            UIBezierPath(roundedRect: rect, cornerRadius: size.height * 0.18).addClip()
            content(rect)
        }
    }
}

/// A list on the car screen, always short.
@MainActor
final class CarList {
    let template: CPListTemplate
    private let content: () -> [CarSection]
    private let artwork: CarArtwork
    private let limit: Int
    private var shown: [[String]]?
    private var items: [CPListItem] = []
    private var pictures: Task<Void, Never>?

    /// Apple's own limit while driving. Kept when parked too: nobody gets used to a longer list.
    nonisolated static let limit = 12

    init(title: String, empty: String, artwork: CarArtwork, limit: Int = CarList.limit, content: @escaping () -> [CarSection]) {
        self.artwork = artwork
        self.limit = limit
        self.content = content
        template = CPListTemplate(title: title, sections: [])
        template.emptyViewTitleVariants = [empty]
        reload()
    }

    deinit { pictures?.cancel() }

    /// Reads the content again. When the lines are the same, only their state changes:
    /// sending the list again would lose the place where the driver was.
    func reload() {
        let built = Self.short(content(), limit: min(limit, CPListTemplate.maximumItemCount))
        let rows = built.flatMap(\.rows)
        let signature = built.map { [$0.title ?? ""] + $0.rows.flatMap(\.signature) }
        if signature == shown {
            for (item, row) in zip(items, rows) { update(item, row) }
            // Pictures missed without network.
            if pictures == nil { loadPictures(rows) }
            return
        }
        shown = signature
        items = []
        template.updateSections(built.map { section in
            let list = section.rows.map(item)
            items += list
            return CPListSection(items: list, header: section.title, sectionIndexTitle: nil)
        })
        loadPictures(rows)
    }

    private func item(_ row: CarRow) -> CPListItem {
        let item = CPListItem(text: row.title, detailText: row.detail,
                              image: row.art.map { artwork.ready($0) ?? artwork.placeholder($0) })
        item.accessoryType = row.opens ? .disclosureIndicator : .none
        update(item, row)
        return item
    }

    private func update(_ item: CPListItem, _ row: CarRow) {
        // Always the latest one: the tracks of an album can change without its line changing.
        item.handler = { _, done in
            Task { @MainActor in
                await row.action()
                done()
            }
        }
        if item.detailText != row.detail { item.setDetailText(row.detail) }
        if item.isPlaying != row.playing { item.isPlaying = row.playing }
        let progress = CGFloat(row.progress ?? 0)
        if item.playbackProgress != progress { item.playbackProgress = progress }
    }

    /// Logos and covers arrive one by one, a few at a time.
    private func loadPictures(_ rows: [CarRow]) {
        pictures?.cancel()
        pictures = nil
        let missing = zip(items, rows).compactMap { item, row in
            row.art.flatMap { art in artwork.ready(art) == nil ? (item, art) : nil }
        }
        guard !missing.isEmpty else { return }
        pictures = Task { [weak self, artwork] in
            await withTaskGroup(of: Void.self) { group in
                for lane in 0..<min(6, missing.count) {
                    group.addTask { @MainActor in
                        for i in stride(from: lane, to: missing.count, by: 6) {
                            guard !Task.isCancelled else { return }
                            let (item, art) = missing[i]
                            if let image = await artwork.load(art), !Task.isCancelled { item.setImage(image) }
                        }
                    }
                }
            }
            if !Task.isCancelled { self?.pictures = nil }
        }
    }

    /// The first lines only, whatever the section they are in.
    static func short(_ sections: [CarSection], limit: Int) -> [CarSection] {
        var left = limit
        return sections.compactMap { section in
            let rows = Array(section.rows.prefix(left))
            left -= rows.count
            return rows.isEmpty ? nil : CarSection(title: section.title, rows: rows)
        }
    }
}

/// The albums played last, on the iPhone or in the car: chosen before leaving, they are found again without searching.
/// Only "artist · album" is kept, never the address of a track: it can hold the key of a server.
@MainActor
enum RecentAlbums {
    private static let key = "recent-albums"
    static var names: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    static func add(_ items: [MediaItem]) {
        guard let first = items.first, first.kind == .track, !first.subtitle.isEmpty else { return }
        UserDefaults.standard.set(Array(([first.subtitle] + names.filter { $0 != first.subtitle }).prefix(30)), forKey: key)
    }
}

/// A long list cut into short ones, in alphabetical order: no more than 12 lines each, and no keyboard.
/// CarPlay has its own A to Z index, but a car that only shows 12 lines would never reach the end of the alphabet.
enum CarIndex {
    /// Always the same letters together: their place on the screen can be learned.
    private static let letters = ["AB", "CD", "EF", "GH", "IJ", "KL", "MN", "OP", "QR", "ST", "UVWXYZ"]

    /// Where a name is looked for: without accents, and "The Beatles" at B, as in Apple Music.
    static func key(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        let plain = folded.drop { !$0.isLetter && !$0.isNumber }
        // "!!!" is a band too.
        if plain.isEmpty { return folded }
        return plain.hasPrefix("the ") && plain.count > 4 ? String(plain.dropFirst(4)) : String(plain)
    }

    /// The groups of letters that hold something, "#" first: digits and other alphabets.
    static func byLetter<T>(_ sorted: [T], name: (T) -> String) -> [(title: String, items: [T])] {
        let groups = Dictionary(grouping: sorted) { item -> Int in
            guard let first = key(name(item)).uppercased().first else { return -1 }
            return letters.firstIndex { $0.contains(first) } ?? -1
        }
        return groups.sorted { $0.key < $1.key }.map { index, items in
            guard index >= 0, let from = letters[index].first, let to = letters[index].last else { return ("#", items) }
            return ("\(from) – \(to)", items)
        }
    }

    /// Up to 12 pieces of the same size, named after their first and last lines.
    static func pieces<T>(_ sorted: [T], limit: Int, name: (T) -> String) -> [(title: String, items: [T])] {
        let size = max(limit, (sorted.count + limit - 1) / limit)
        return stride(from: 0, to: sorted.count, by: size).map { start in
            let items = Array(sorted[start..<min(start + size, sorted.count)])
            let ends = [items.first, items.last].compactMap { $0.map(name) }
            return (items.count == 1 ? ends[0] : ends.joined(separator: " – "), items)
        }
    }
}

/// The CarPlay screen. iOS can start Player for it alone, with the iPhone locked and no window.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var car: CPInterfaceController?
    private var artwork = CarArtwork(scale: 2)
    private var tabs: [CarList] = []
    /// Lists opened from a tab.
    private var opened: [CarList] = []
    private var watching: Set<AnyCancellable> = []
    /// The error on screen, if any.
    private var alert: CPAlertTemplate?
    /// What the engine was doing when the error was shown.
    private var alertContext = (requests: 0, playing: false)
    /// Counts the albums asked for: only the last one plays.
    private var albumRequests = 0
    /// Last time the podcasts and the servers were asked again.
    private static var refreshedAt = Date.distantPast

    private let engine = AudioEngine.shared
    private let store = StationStore.shared
    private let podcasts = PodcastStore.shared
    private let folders = FolderLibrary.shared
    private let plex = PlexLibrary.shared
    private let subsonic = SubsonicLibrary.shared

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        if AppLaunch.start(fromCar: true) { Self.refreshedAt = Date() } else { AlarmClock.shared.carConnected() }
        car = interfaceController
        engine.inCar = true
        interfaceController.delegate = self
        artwork = CarArtwork(scale: interfaceController.carTraitCollection.displayScale)
        let stations = [favoritesTab(), radiosTab()]
        // No favorite yet: the first screen is not an empty one.
        tabs = (store.favoriteStations.isEmpty ? stations.reversed() : stations) + [podcastsTab(), albumsTab()]
        // Before the root: iOS can show Now Playing by itself.
        CPNowPlayingTemplate.shared.add(self)
        updateNowPlaying()
        let root = CPTabBarTemplate(templates: tabs.prefix(CPTabBarTemplate.maximumTabCount).map(\.template))
        interfaceController.setRootTemplate(root, animated: false) { [weak self] _, _ in
            Task { @MainActor in self?.showDrivingNotice() }
        }
        watch()
        refreshIfNeeded()
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        watching = []
        CPNowPlayingTemplate.shared.remove(self)
        tabs = []; opened = []
        alert = nil
        car = nil
        engine.inCar = false
    }

    /// Follows the stores. They publish just before they change: everything is read on the next turn.
    private func watch() {
        let lists: [AnyPublisher<Void, Never>] = [
            store.objectWillChange.eraseToAnyPublisher(), podcasts.objectWillChange.eraseToAnyPublisher(),
            folders.objectWillChange.eraseToAnyPublisher(), plex.objectWillChange.eraseToAnyPublisher(),
            subsonic.objectWillChange.eraseToAnyPublisher()
        ]
        // Podcast feeds arrive one after the other, and an index album by album.
        Publishers.MergeMany(lists)
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] in self?.reload(); self?.updateNowPlaying() }
            .store(in: &watching)
        // Without the iPhone window, nobody else gives the engine the list for next and previous.
        store.$stations.receive(on: DispatchQueue.main)
            .sink { [weak self] in if self?.engine.stations != StationStore.ownStationsFirst($0) { self?.engine.stations = $0 } }
            .store(in: &watching)
        Publishers.Merge3(engine.$current.map { _ in () }, engine.$isPlaying.map { _ in () }, engine.$queueIndex.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.reload(); self?.updateNowPlaying(); self?.dismissOldAlert() }
            .store(in: &watching)
        engine.$errorMessage.dropFirst().removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.show(error: $0) }
            .store(in: &watching)
    }

    /// The car screen has no refresh button. Player may have been running since yesterday, or have been started
    /// in a garage without network: what is old or failed is asked again.
    private func refreshIfNeeded() {
        let age = Date().timeIntervalSince(Self.refreshedAt)
        guard age > 60 else { return }
        Task {
            await Artwork.shared.retryFailures()
            reload()
        }
        let oldFeeds = age > 1800 || podcasts.podcasts.contains { !$0.loaded }
        var retryPlex = false, retrySubsonic = false
        if case .failed = plex.state { retryPlex = true }
        // Launched without network, it can say it is ready with nothing in it.
        if plex.isSignedIn, plex.albums.isEmpty, plex.state == .ready { retryPlex = true }
        if case .failed = subsonic.state { retrySubsonic = true }
        guard oldFeeds || retryPlex || retrySubsonic else { return }
        Self.refreshedAt = Date()
        if oldFeeds { Task { await podcasts.refresh() } }
        if retryPlex { Task { await plex.start() } }
        if retrySubsonic { Task { await subsonic.start() } }
    }

    private func reload() { (tabs + opened).forEach { $0.reload() } }

    // MARK: Radios

    private func favoritesTab() -> CarList {
        let list = CarList(title: "Favoris".loc, empty: "Aucun favori".loc, artwork: artwork) { [weak self] in
            guard let self else { return [] }
            return [CarSection(rows: self.store.favoriteStations.map(self.row))]
        }
        list.template.tabTitle = "Favoris".loc
        list.template.tabImage = UIImage(systemName: "star")
        return list
    }

    private func radiosTab() -> CarList {
        let list = CarList(title: "Radios".loc, empty: "Aucune radio pour l'instant".loc, artwork: artwork) { [weak self] in
            guard let self else { return [] }
            return [CarSection(rows: self.store.displayGroups.map { group in
                CarRow(id: "group " + group, title: group.loc, opens: true) { [weak self] in await self?.openCategory(group) }
            })]
        }
        list.template.tabTitle = "Radios".loc
        list.template.tabImage = UIImage(systemName: "dot.radiowaves.left.and.right")
        return list
    }

    private func openCategory(_ group: String) async {
        await open(title: group.loc, empty: "Aucune radio pour l'instant".loc) { [weak self] in
            guard let self else { return [] }
            return [CarSection(rows: self.store.stations.filter { $0.group == group }.prefix(CarList.limit).map(self.row))]
        }
    }

    private func row(_ s: Station) -> CarRow {
        CarRow(id: s.url, title: s.cleanTitle, detail: s.style.isEmpty ? nil : s.style, art: .station(s),
               playing: engine.isPlaying && engine.current?.id == s.url) { [weak self] in
            guard let self else { return }
            // Already playing: starting it again would only cut the sound.
            if !(self.engine.isPlaying && self.engine.current?.id == s.url) { self.engine.play(s) }
            await self.showNowPlaying()
        }
    }

    // MARK: Podcasts

    private func podcastsTab() -> CarList {
        let list = CarList(title: "Podcasts".loc, empty: "Aucun podcast pour l'instant".loc, artwork: artwork) { [weak self] in
            guard let self else { return [] }
            let started = self.podcasts.podcasts.flatMap { $0.episodes.prefix(30) }
                .filter { EpisodeProgress.isInProgress($0.id) }
                .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            let fresh = self.podcasts.latest.filter { !EpisodeProgress.isPlayed($0.id) && !EpisodeProgress.isInProgress($0.id) }
            let shows = CarRow(id: "podcasts", title: "Mes podcasts".loc, opens: true) { [weak self] in await self?.openPodcasts() }
            return [CarSection(title: "Reprendre".loc, rows: started.prefix(3).map(self.row)),
                    CarSection(title: "Nouveaux épisodes".loc, rows: fresh.prefix(5).map(self.row)),
                    CarSection(title: "Podcasts".loc, rows: self.podcasts.podcasts.isEmpty ? [] : [shows])]
        }
        list.template.tabTitle = "Podcasts".loc
        list.template.tabImage = UIImage(systemName: "mic")
        return list
    }

    /// The subscriptions with the latest episodes first.
    private func openPodcasts() async {
        await open(title: "Mes podcasts".loc, empty: "Aucun podcast pour l'instant".loc) { [weak self] in
            guard let self else { return [] }
            let shows = self.podcasts.podcasts.map { ($0, $0.episodes.first?.date ?? .distantPast) }.sorted { $0.1 > $1.1 }
            return [CarSection(rows: shows.prefix(CarList.limit).map { p, _ in
                CarRow(id: "podcast " + p.feedURL, title: p.title, detail: p.author.isEmpty ? nil : p.author,
                       art: .cover(p.artwork, symbol: "mic"), opens: true) { [weak self] in await self?.openPodcast(p) }
            })]
        }
    }

    private func openPodcast(_ p: Podcast) async {
        await open(title: p.title, empty: "Aucun épisode pour l'instant".loc) { [weak self] in
            guard let self else { return [] }
            return [CarSection(rows: (self.podcasts.podcast(p.feedURL)?.episodes ?? []).prefix(CarList.limit).map(self.row))]
        }
    }

    private func row(_ e: Episode) -> CarRow {
        let when = e.date.map(episodeDate)
        let length = (EpisodeProgress.remaining(for: e.id) ?? e.duration).map(shortDuration)
        return CarRow(id: e.id, title: e.title, detail: ([e.podcastTitle] + [when, length].compactMap { $0 }).joined(separator: " · "),
                      art: .cover(e.artwork, symbol: "mic"),
                      progress: EpisodeProgress.isPlayed(e.id) ? 1 : EpisodeProgress.fraction(for: e.id),
                      playing: engine.isPlaying && engine.current?.id == e.id) { [weak self] in
            guard let self else { return }
            if self.engine.current?.id != e.id { self.engine.play([e.item]) }
            else if !self.engine.isPlaying { self.engine.togglePlay() }
            await self.showNowPlaying()
        }
    }

    // MARK: Albums

    private func albumsTab() -> CarList {
        let list = CarList(title: "Albums".loc, empty: "Aucun album pour l'instant".loc, artwork: artwork) { [weak self] in
            self?.albumSections() ?? []
        }
        list.template.tabTitle = "Albums".loc
        list.template.tabImage = UIImage(systemName: "square.stack")
        return list
    }

    /// An album of one of the three sources. Its line is only built when it is shown.
    private struct CarAlbum {
        var id: String
        var title: String
        var artist: String
        var row: () -> CarRow
        /// Same text as the subtitle of its tracks.
        var name: String { artist.isEmpty ? title : artist + " · " + title }

        /// The artist of a track is not always the one of the album: guests, compilations.
        func mayHold(trackNamed name: String) -> Bool {
            let various = ["", "various artists", "various", "artistes divers", "artistes variés", "compilation"]
            return various.contains(artist.lowercased()) || name.localizedCaseInsensitiveContains(artist)
        }
    }

    private func allAlbums() -> [CarAlbum] {
        LibraryAlbum.all().map { a in
            switch a {
            case .folder(let a): return album(a)
            case .plex(let a): return album(a)
            case .subsonic(let a): return album(a)
            }
        }
    }

    /// The albums played last, then a few others from the library. The whole library is behind one line.
    private func albumSections() -> [CarSection] {
        let all = allAlbums()

        let names = RecentAlbums.names
        let titles = Set(names.map(Self.albumTitle))
        let sameTitle = Dictionary(grouping: all.filter { titles.contains($0.title) }, by: \.title)
        var seen = Set<String>()
        let recent = names.compactMap { name -> CarAlbum? in
            let found = sameTitle[Self.albumTitle(name)] ?? []
            return found.first { $0.name == name } ?? found.first { $0.mayHold(trackNamed: name) }
        }.filter { seen.insert($0.id).inserted }.prefix(8)
        seen = Set(recent.map(\.id))
        var others: [CarAlbum] = []
        for a in all where others.count <= CarList.limit - recent.count && seen.insert(a.id).inserted { others.append(a) }
        var browse: [CarRow] = []
        // Everything does not fit: one line is given to the artists.
        if recent.count + others.count > CarList.limit {
            others.removeLast(2)
            browse = [CarRow(id: "artists", title: "Par artiste".loc, opens: true) { [weak self] in await self?.openArtists() }]
        }
        return [CarSection(rows: browse), CarSection(title: "Écoutés récemment".loc, rows: recent.map { $0.row() }),
                CarSection(title: "Ma bibliothèque".loc, rows: others.map { $0.row() })]
    }

    private struct CarArtist {
        var name: String
        var albums: [CarAlbum]
    }

    /// Letters, then artists, then albums. The library is read once, when the first list opens.
    private func openArtists() async {
        let albums = allAlbums()
        // The same artist can be written differently in two sources.
        let artists = Dictionary(grouping: albums) { CarIndex.key($0.artist.isEmpty ? $0.title : $0.artist) }
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { CarArtist(name: $1[0].artist.isEmpty ? $1[0].title : $1[0].artist, albums: $1) }
        if artists.count <= CarList.limit { return await open(artists, title: "Par artiste".loc) }
        await open(CarIndex.byLetter(artists, name: \.name), title: "Par artiste".loc)
    }

    /// Groups of artists: letters, or the pieces of a group that is still too long.
    private func open(_ groups: [(title: String, items: [CarArtist])], title: String) async {
        let rows = groups.map { group in
            CarRow(id: "artists " + group.title, title: group.title, opens: true) { [weak self] in
                let pieces = CarIndex.pieces(group.items, limit: CarList.limit, name: \.name)
                if pieces.count > 1 { await self?.open(pieces, title: group.title) } else { await self?.open(group.items, title: group.title) }
            }
        }
        await open(title: title, empty: "Aucun album pour l'instant".loc) { [CarSection(rows: rows)] }
    }

    private func open(_ artists: [CarArtist], title: String) async {
        await open(title: title, empty: "Aucun album pour l'instant".loc, limit: max(CarList.limit, artists.count)) { [weak self] in
            [CarSection(rows: artists.map { artist in
                // A single album plays at once.
                var row = artist.albums[0].row()
                row.title = artist.name
                guard artist.albums.count > 1 else {
                    row.detail = artist.albums[0].title
                    return row
                }
                row.id = "artist " + artist.name
                row.detail = String(localized: "\(artist.albums.count) albums")
                row.opens = true
                row.playing = false
                row.action = { await self?.open(artist) }
                return row
            })]
        }
    }

    private func open(_ artist: CarArtist) async {
        let albums = artist.albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        await open(title: artist.name, empty: "Aucun album pour l'instant".loc, limit: max(CarList.limit, albums.count)) {
            [CarSection(rows: albums.map { $0.row() })]
        }
    }

    private static func albumTitle(_ name: String) -> String {
        name.range(of: " · ").map { String(name[$0.upperBound...]) } ?? name
    }

    private func album(_ a: FolderAlbum) -> CarAlbum {
        CarAlbum(id: "folder " + a.id, title: a.title, artist: a.artist) { [self] in
            row(id: a.id, title: a.title, artist: a.artist, art: .cover(folders.artworkURL(a), symbol: "opticaldisc")) { [folders] in
                folders.items(for: a)
            }
        }
    }

    private func album(_ a: PlexAlbum) -> CarAlbum {
        CarAlbum(id: "plex " + a.id, title: a.title, artist: a.artist) { [self] in
            // The covers come from the server: they are asked for again once it answers.
            let server = plex.state == .ready ? "plex " : "plex offline "
            let art = CarArt.album(key: server + a.id + " " + (plex.customCovers[a.id] ?? a.thumb ?? "")) { [plex] in
                plex.artworkURL(a) ?? plex.cachedItems[a.id]?.first?.artworkURL
            }
            return row(id: a.id, title: a.title, artist: a.artist, art: art) { [plex] in await plex.playableItems(of: a) }
        }
    }

    private func album(_ a: SubsonicAlbum) -> CarAlbum {
        CarAlbum(id: "subsonic " + a.id, title: a.title, artist: a.artist) { [self] in
            let art = CarArt.album(key: "subsonic " + a.id + " " + (subsonic.customCovers[a.id] ?? a.coverArt ?? "")) { [subsonic] in
                subsonic.artworkURL(a)
            }
            return row(id: a.id, title: a.title, artist: a.artist, art: art) { [subsonic] in await subsonic.playableItems(of: a) }
        }
    }

    private func row(id: String, title: String, artist: String, art: CarArt,
                     tracks: @escaping @MainActor () async -> [MediaItem]) -> CarRow {
        CarRow(id: "album " + id, title: title, detail: artist.isEmpty ? nil : artist, art: art) { [weak self] in
            guard let self else { return }
            self.albumRequests += 1
            let request = self.albumRequests, playing = self.engine.playRequests
            let items = await tracks()
            // Something else was started, or CarPlay left, while a slow server was answering.
            guard self.car != nil, self.albumRequests == request, self.engine.playRequests == playing else { return }
            guard !items.isEmpty else {
                self.show(error: "Player n'a pas pu lire les morceaux de cet album. Vérifie ta connexion, puis réessaie.".loc)
                return
            }
            // Already on this album: its place is kept, unless it was played to the end.
            if !self.engine.isQueueOver, let current = self.engine.current, items.contains(where: { $0.id == current.id }) {
                if !self.engine.isPlaying { self.engine.togglePlay() }
            } else {
                self.engine.play(items)
            }
            await self.showNowPlaying()
        }
    }

    // MARK: Navigation

    /// CarPlay refuses a sixth screen, and closes the app. Now Playing and its queue may still come above a list.
    private static let deepest = 5

    private func open(title: String, empty: String, limit: Int = CarList.limit, content: @escaping () -> [CarSection]) async {
        guard let car else { return }
        // Only in a very large library: the list of artists leaves its place to the albums.
        if car.topTemplate !== CPNowPlayingTemplate.shared, car.templates.count >= Self.deepest - 1 {
            _ = try? await car.popTemplate(animated: false)
        }
        let list = CarList(title: title, empty: empty, artwork: artwork, limit: limit, content: content)
        opened.append(list)
        _ = try? await car.pushTemplate(list.template, animated: true)
    }

    private func showNowPlaying() async {
        guard let car else { return }
        let screen = CPNowPlayingTemplate.shared
        // CarPlay refuses the same template twice.
        guard car.topTemplate !== screen else { return }
        if car.templates.contains(where: { $0 === screen }) { _ = try? await car.pop(to: screen, animated: true) }
        else { _ = try? await car.pushTemplate(screen, animated: true) }
    }

    /// An error on the car screen, removed as soon as something else plays.
    private func show(error: String?) {
        guard let car else { return }
        guard let error else { dismissAlert(); return }
        guard car.presentedTemplate == nil else { return }
        let ok = CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in self?.closeAlert() }
        let shown = CPAlertTemplate(titleVariants: [error], actions: [ok])
        alert = shown
        alertContext = (engine.playRequests, engine.isPlaying)
        car.presentTemplate(shown, animated: true, completion: nil)
    }

    private func dismissAlert() {
        if let alert, car?.presentedTemplate === alert { closeAlert() }
        alert = nil
    }

    /// The error may have taken the place of the driving notice.
    private func closeAlert() {
        car?.dismissTemplate(animated: true) { [weak self] _, _ in
            Task { @MainActor in self?.showDrivingNotice() }
        }
    }

    /// An album that could not be read is not an error of the engine: it leaves when something is started, by voice or
    /// from the steering wheel.
    private func dismissOldAlert() {
        guard alert != nil else { return }
        if engine.playRequests != alertContext.requests || (engine.isPlaying && !alertContext.playing) { dismissAlert() }
    }

    /// First time in a car: nothing can be chosen on the car screen before it is accepted.
    private func showDrivingNotice() {
        guard let car, car.presentedTemplate == nil, !DrivingNotice.accepted else { return }
        let accept = CPAlertAction(title: "J'accepte".loc, style: .default) { [weak self] _ in
            DrivingNotice.accept()
            self?.car?.dismissTemplate(animated: true, completion: nil)
        }
        car.presentTemplate(CPAlertTemplate(titleVariants: DrivingNotice.short.map(\.loc), actions: [accept]), animated: true, completion: nil)
    }

    // MARK: Now Playing

    /// Favorite for a radio station, speed for an episode, queue for an album.
    private func updateNowPlaying() {
        let screen = CPNowPlayingTemplate.shared
        var buttons: [CPNowPlayingButton] = []
        if let s = engine.current?.station, store.contains(s.url),
           let star = UIImage(systemName: store.isFavorite(s) ? "star.fill" : "star") {
            buttons = [CPNowPlayingImageButton(image: star) { [weak self] _ in self?.store.toggleFavorite(s) }]
        } else if engine.current?.kind == .episode {
            buttons = [CPNowPlayingPlaybackRateButton { [weak self] _ in self?.nextRate() }]
        }
        let state = (engine.current?.id ?? "") + " " + (engine.current?.station.map { "\(store.contains($0.url)) \(store.isFavorite($0))" } ?? "")
        if state != nowPlayingState {
            nowPlayingState = state
            screen.updateNowPlayingButtons(buttons)
        }
        let queue = !engine.isLive && engine.queue.count > 1
        if screen.isUpNextButtonEnabled != queue {
            screen.upNextTitle = "À suivre".loc
            screen.isUpNextButtonEnabled = queue
        }
    }
    private var nowPlayingState: String?

    /// Same speeds as in the iPhone player, one after the other.
    private func nextRate() {
        engine.setRate(AudioEngine.rates.first { $0 > engine.rate } ?? AudioEngine.rates[0])
    }

    private func openQueue() async {
        guard let car, car.topTemplate === CPNowPlayingTemplate.shared else { return }
        if car.templates.count >= Self.deepest {
            _ = try? await car.popToRootTemplate(animated: false)
            // Just taken off the screen, it is refused for a moment.
            for _ in 0..<10 where car.topTemplate !== CPNowPlayingTemplate.shared {
                if (try? await car.pushTemplate(CPNowPlayingTemplate.shared, animated: false)) != true { try? await Task.sleep(for: .milliseconds(100)) }
            }
        }
        await open(title: "À suivre".loc, empty: "Aucun album pour l'instant".loc) { [weak self] in
            guard let self else { return [] }
            // The track being played, then the next ones.
            let next = self.engine.queue.enumerated().dropFirst(self.engine.queueIndex).prefix(CarList.limit)
            return [CarSection(rows: next.map { index, item in
                CarRow(id: item.id, title: item.title, detail: item.duration.map(formatTime),
                       playing: self.engine.isPlaying && self.engine.queueIndex == index) { [weak self] in
                    guard let self else { return }
                    // The queue may have changed since the list was drawn.
                    if self.engine.queue.indices.contains(index), self.engine.queue[index].id == item.id { self.engine.jump(to: index) }
                    await self.showNowPlaying()
                }
            })]
        }
    }
}

extension CarPlaySceneDelegate: CPInterfaceControllerDelegate {
    /// Back on a list: started and finished episodes have moved.
    func templateWillAppear(_ template: CPTemplate, animated: Bool) {
        (tabs + opened).first { $0.template === template }?.reload()
        if tabs.contains(where: { $0.template === template }) { refreshIfNeeded() }
    }

    /// Lists the driver came back from are no longer kept up to date.
    func templateDidAppear(_ template: CPTemplate, animated: Bool) {
        guard let car else { return }
        opened.removeAll { old in !car.templates.contains { $0 === old.template } }
    }
}

extension CarPlaySceneDelegate: CPNowPlayingTemplateObserver {
    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ template: CPNowPlayingTemplate) {
        Task { @MainActor in await self.openQueue() }
    }
}
