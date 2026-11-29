import Foundation
import Network

/// Un Chromecast (ou enceinte, télé compatible Google Cast) trouvé sur le réseau local.
struct CastDevice: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let endpoint: NWEndpoint
}

/// Diffusion Google Cast : découverte Bonjour, puis le récepteur multimédia par défaut de Google.
@MainActor
final class CastManager: ObservableObject {
    @Published private(set) var devices: [CastDevice] = []
    @Published private(set) var active: CastDevice?
    @Published private(set) var state = ""
    weak var engine: AudioEngine?

    private var browser: NWBrowser?
    private var session: CastSession?

    var isCasting: Bool { active != nil }
    var hasMedia: Bool { session?.hasMedia ?? false }

    /// La recherche déclenche la demande d'accès au réseau local : seulement après l'accueil.
    func startDiscovery() {
        guard browser == nil, AppSettings.shared.onboarded else { return }
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_googlecast._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            var list: [CastDevice] = []
            for r in results {
                guard case let .service(name, _, _, _) = r.endpoint else { continue }
                var friendly = name
                if case let .bonjour(txt) = r.metadata, let fn = txt["fn"], !fn.isEmpty { friendly = fn }
                list.append(CastDevice(name: friendly, endpoint: r.endpoint))
            }
            list.sort { $0.name.localizedCompare($1.name) == .orderedAscending }
            Task { @MainActor in self?.devices = list }
        }
        b.start(queue: .main)
        browser = b
    }

    func connect(_ d: CastDevice) {
        session?.close()
        let s = CastSession(endpoint: d.endpoint)
        s.onClosed = { [weak self] in Task { @MainActor in self?.closed(d) } }
        s.onStatus = { [weak self] playerState, time, idleReason in
            Task { @MainActor in
                self?.state = playerState
                self?.engine?.castProgress(time, finished: playerState == "IDLE" && idleReason == "FINISHED")
            }
        }
        s.open()
        session = s
        active = d
        engine?.restartCurrent()
    }

    func disconnect() {
        guard active != nil else { return }
        session?.close()
        session = nil
        active = nil
        engine?.restartCurrent()
    }

    private func closed(_ d: CastDevice) {
        guard active == d else { return }
        session = nil
        active = nil
        engine?.restartCurrent()
    }

    func load(url: URL, live: Bool, title: String, artist: String, image: String?) {
        session?.load(url: url, live: live, title: title, artist: artist, image: image)
    }

    func pause() { session?.media("PAUSE") }
    func resume() { session?.media("PLAY") }
    func stopMedia() { session?.media("STOP") }
    func seek(_ seconds: Double) { session?.media("SEEK", ["currentTime": seconds]) }
    func setVolume(_ level: Double) { session?.setVolume(level) }
}

/// Connexion TLS au Chromecast (port 8009) et messages du protocole Cast v2.
final class CastSession {
    static let appID = "CC1AD845"
    private let nsConnection = "urn:x-cast:com.google.cast.tp.connection"
    private let nsHeartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
    private let nsReceiver = "urn:x-cast:com.google.cast.receiver"
    private let nsMedia = "urn:x-cast:com.google.cast.media"

    private let conn: NWConnection
    private var buffer = Data()
    private var transportId: String?
    private var sessionId: String?
    private var mediaSessionId: Int?
    private var pendingLoad: [String: Any]?
    private var requestId = 0
    private var timer: Timer?
    private var closedOnce = false

    var hasMedia: Bool { mediaSessionId != nil }
    var onStatus: ((String, Double, String) -> Void)?
    var onClosed: (() -> Void)?

    init(endpoint: NWEndpoint) {
        let tls = NWProtocolTLS.Options()
        // Les Chromecast utilisent un certificat auto-signé.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, complete in complete(true) }, .main)
        conn = NWConnection(to: endpoint, using: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()))
    }

    func open() {
        conn.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .ready:
                self.send(self.nsConnection, ["type": "CONNECT"])
                self.send(self.nsReceiver, ["type": "GET_STATUS", "requestId": self.nextId()])
                self.timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
            case .failed, .cancelled:
                self.finish()
            default:
                break
            }
        }
        conn.start(queue: .main)
        receive()
    }

    func close() {
        if let sid = sessionId { send(nsReceiver, ["type": "STOP", "requestId": nextId(), "sessionId": sid]) }
        closedOnce = true
        timer?.invalidate()
        conn.cancel()
    }

    private func finish() {
        timer?.invalidate()
        guard !closedOnce else { return }
        closedOnce = true
        onClosed?()
    }

    private func tick() {
        send(nsHeartbeat, ["type": "PING"])
        if let tid = transportId, mediaSessionId != nil {
            send(nsMedia, ["type": "GET_STATUS", "requestId": nextId()], to: tid)
        }
    }

    private func nextId() -> Int { requestId += 1; return requestId }

    // MARK: Commandes

    func load(url: URL, live: Bool, title: String, artist: String, image: String?) {
        var meta: [String: Any] = ["metadataType": 3, "title": title, "artist": artist]
        if let image, image.hasPrefix("http") { meta["images"] = [["url": image]] }
        let msg: [String: Any] = [
            "type": "LOAD", "requestId": nextId(), "autoplay": true,
            "media": ["contentId": url.absoluteString, "contentType": Self.contentType(url),
                      "streamType": live ? "LIVE" : "BUFFERED", "metadata": meta]
        ]
        mediaSessionId = nil
        if let tid = transportId {
            send(nsMedia, msg, to: tid)
        } else {
            pendingLoad = msg
            send(nsReceiver, ["type": "LAUNCH", "appId": Self.appID, "requestId": nextId()])
        }
    }

    func media(_ type: String, _ extra: [String: Any] = [:]) {
        guard let tid = transportId, let sid = mediaSessionId else { return }
        var m = extra
        m["type"] = type
        m["requestId"] = nextId()
        m["mediaSessionId"] = sid
        send(nsMedia, m, to: tid)
    }

    func setVolume(_ level: Double) {
        send(nsReceiver, ["type": "SET_VOLUME", "requestId": nextId(), "volume": ["level": min(1, max(0, level))]])
    }

    static func contentType(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "m3u8": return "application/x-mpegURL"
        case "aac": return "audio/aac"
        case "m4a", "mp4": return "audio/mp4"
        case "flac": return "audio/flac"
        case "ogg", "oga": return "audio/ogg"
        case "wav": return "audio/wav"
        default: return "audio/mpeg"
        }
    }

    // MARK: Réception

    private func handle(_ ns: String, _ json: [String: Any]) {
        guard let type = json["type"] as? String else { return }
        switch type {
        case "PING":
            send(nsHeartbeat, ["type": "PONG"])
        case "RECEIVER_STATUS":
            let apps = ((json["status"] as? [String: Any])?["applications"] as? [[String: Any]]) ?? []
            guard let app = apps.first(where: { ($0["appId"] as? String) == Self.appID }),
                  let tid = app["transportId"] as? String else { return }
            sessionId = app["sessionId"] as? String
            if transportId != tid {
                transportId = tid
                send(nsConnection, ["type": "CONNECT"], to: tid)
            }
            if let load = pendingLoad {
                pendingLoad = nil
                send(nsMedia, load, to: tid)
            }
        case "MEDIA_STATUS":
            guard let st = (json["status"] as? [[String: Any]])?.first else { return }
            if let id = st["mediaSessionId"] as? Int { mediaSessionId = id }
            let state = st["playerState"] as? String ?? ""
            let time = st["currentTime"] as? Double ?? 0
            onStatus?(state, time, st["idleReason"] as? String ?? "")
        case "CLOSE":
            finish()
        default:
            break
        }
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.drain()
            }
            if done || error != nil { self.finish(); return }
            self.receive()
        }
    }

    private func drain() {
        while buffer.count >= 4 {
            let b = [UInt8](buffer.prefix(4))
            let len = Int(b[0]) << 24 | Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3])
            guard buffer.count >= 4 + len else { return }
            let bytes = [UInt8](buffer)
            let msg = Array(bytes[4..<(4 + len)])
            buffer = Data(bytes[(4 + len)...])
            if let m = Self.decode(msg) { handle(m.0, m.1) }
        }
    }

    // MARK: Protobuf minimal (CastMessage)

    private func send(_ ns: String, _ payload: [String: Any], to dest: String = "receiver-0") {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        var msg = Data()
        msg += Self.varintField(1, 0)
        msg += Self.stringField(2, "sender-0")
        msg += Self.stringField(3, dest)
        msg += Self.stringField(4, ns)
        msg += Self.varintField(5, 0)
        msg += Self.stringField(6, json)
        let n = UInt32(msg.count)
        var frame = Data([UInt8(n >> 24 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)])
        frame += msg
        conn.send(content: frame, completion: .contentProcessed { _ in })
    }

    private static func varint(_ value: Int) -> Data {
        var v = UInt64(value)
        var d = Data()
        repeat {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { byte |= 0x80 }
            d.append(byte)
        } while v != 0
        return d
    }

    private static func varintField(_ field: Int, _ value: Int) -> Data {
        Data([UInt8(field << 3)]) + varint(value)
    }

    private static func stringField(_ field: Int, _ s: String) -> Data {
        let bytes = Data(s.utf8)
        return Data([UInt8(field << 3 | 2)]) + varint(bytes.count) + bytes
    }

    private static func decode(_ bytes: [UInt8]) -> (String, [String: Any])? {
        var i = 0
        var ns = "", body = ""
        func readVarint() -> Int {
            var result = 0, shift = 0
            while i < bytes.count {
                let b = bytes[i]
                i += 1
                result |= Int(b & 0x7F) << shift
                if b & 0x80 == 0 { break }
                shift += 7
            }
            return result
        }
        while i < bytes.count {
            let key = readVarint()
            let field = key >> 3, wire = key & 7
            if wire == 0 {
                _ = readVarint()
            } else if wire == 2 {
                let n = readVarint()
                guard n >= 0, i + n <= bytes.count else { break }
                let s = String(decoding: bytes[i..<(i + n)], as: UTF8.self)
                i += n
                if field == 4 { ns = s } else if field == 6 { body = s }
            } else {
                break
            }
        }
        guard let d = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return (ns, json)
    }
}
