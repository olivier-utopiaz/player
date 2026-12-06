import AVFoundation
import MediaToolbox
import os

/// Traitement du son en direct, branché sur chaque morceau ou épisode :
/// égaliseur, gain ReplayGain (volume harmonisé), voix renforcée et repérage des silences.
/// Une seule instance, jamais libérée : le fil audio peut l'appeler sans risque.
final class AudioProcessor {
    static let shared = AudioProcessor()

    /// Gain fixe (ReplayGain), en multiplicateur. 1 = inchangé.
    var gain: Float = 1
    /// Voix renforcée : compresse la dynamique et remonte les passages faibles (podcasts).
    var voiceBoost = false
    /// Repère les silences de plus d'un tiers de seconde.
    var detectSilence = false
    /// Appelé sur le fil principal quand un silence commence ou finit.
    var onSilence: ((Bool) -> Void)?
    /// Élément en cours de lecture : l'égaliseur s'y branche s'il est activé en pleine écoute.
    weak var playingItem: AVPlayerItem?

    // Égaliseur : réglages écrits par l'app, lus par le fil audio (verrou non bloquant côté audio).
    static let eqBandCount = 10
    private let eqLock: UnsafeMutablePointer<os_unfair_lock> = {
        let l = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        l.initialize(to: os_unfair_lock())
        return l
    }()
    private let eqGains = UnsafeMutablePointer<Float>.allocate(capacity: AudioProcessor.eqBandCount)
    private var eqOn = false
    private var eqVersion = 0
    /// L'égaliseur est actif (et pas à plat) : le traitement doit être branché, même sans ReplayGain.
    private(set) var equalizerActive = false

    private init() { eqGains.initialize(repeating: 0, count: Self.eqBandCount) }

    /// Nouveaux réglages de l'égaliseur, en dB par bande (nil = éteint).
    func setEqualizer(_ gains: [Float]?) {
        let active = gains.map { g in g.contains { abs($0) >= 0.05 } } ?? false
        os_unfair_lock_lock(eqLock)
        eqOn = active
        if let gains { for i in 0..<Self.eqBandCount { eqGains[i] = i < gains.count ? gains[i] : 0 } }
        eqVersion &+= 1
        os_unfair_lock_unlock(eqLock)
        equalizerActive = active
        // Activé en pleine écoute : on branche le traitement sur ce qui joue, s'il ne l'est pas déjà.
        if active, let item = playingItem, item.audioMix == nil {
            Task { await attach(to: item) }
        }
    }

    /// Copie les réglages pour un branchement, si le verrou est libre (jamais d'attente sur le fil audio).
    fileprivate func readEqualizer(into state: TapState) -> Bool {
        guard os_unfair_lock_trylock(eqLock) else { return false }
        defer { os_unfair_lock_unlock(eqLock) }
        guard state.version != eqVersion else { return false }
        state.version = eqVersion
        state.eqOn = eqOn
        for i in 0..<Self.eqBandCount { state.gains[i] = eqGains[i] }
        return true
    }

    private var sampleRate: Double = 44_100
    private var isFloat = true
    private var envelope: Float = 0
    private var boostGain: Float = 1
    private var silentFrames = 0
    private var inSilence = false

    func reset() {
        envelope = 0; boostGain = 1; silentFrames = 0
        if inSilence { inSilence = false; notify(false) }
    }

    private func notify(_ silent: Bool) {
        DispatchQueue.main.async { [weak self] in self?.onSilence?(silent) }
    }

    fileprivate func prepare(_ format: UnsafePointer<AudioStreamBasicDescription>) {
        sampleRate = format.pointee.mSampleRate > 0 ? format.pointee.mSampleRate : 44_100
        isFloat = format.pointee.mFormatFlags & kAudioFormatFlagIsFloat != 0
    }

    fileprivate func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, state: TapState) {
        guard state.isFloat, frames > 0 else { return }
        let channels = buffers.compactMap { $0.mData?.assumingMemoryBound(to: Float.self) }
        guard !channels.isEmpty else { return }
        let perBuffer = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
        let n = min(perBuffer, frames * max(1, Int(buffers[0].mNumberChannels)))

        // Niveau moyen du bloc (avant traitement), pour les silences et la voix renforcée.
        var sum: Float = 0
        for c in channels { for i in 0..<n { sum += c[i] * c[i] } }
        let rms = (sum / Float(n * channels.count)).squareRoot()

        if detectSilence {
            if rms < 0.008 { silentFrames += frames } else { silentFrames = 0 }
            let silent = Double(silentFrames) / sampleRate > 0.35
            if silent != inSilence { inSilence = silent; notify(silent) }
        }

        var target = gain
        if readEqualizer(into: state) || state.needsCoefficients { state.updateCoefficients() }
        if state.eqOn {
            state.equalize(buffers, frames: frames)
            target *= state.preamp
        }
        if voiceBoost {
            // Enveloppe lente : on vise un niveau constant, sans dépasser x4.
            envelope = envelope == 0 ? rms : envelope * 0.97 + rms * 0.03
            let wanted: Float = envelope > 0.004 ? min(4, max(0.7, 0.12 / envelope)) : boostGain
            boostGain += (wanted - boostGain) * 0.05
            target *= boostGain
        }
        guard abs(target - 1) > 0.001 else { return }
        for c in channels {
            for i in 0..<n {
                // Limiteur doux : jamais de saturation.
                let v = c[i] * target
                let a = abs(v)
                c[i] = a <= 0.8 ? v : (v > 0 ? 1 : -1) * (0.8 + 0.2 * tanh((a - 0.8) / 0.2))
            }
        }
    }

    // MARK: Branchement sur un élément de lecture

    /// Ajoute le traitement à un morceau, un épisode ou une radio.
    /// Sans effet sur les flux HLS (certaines radios) : AVFoundation n'y donne pas accès au son.
    func attach(to item: AVPlayerItem) async {
        if await MainActor.run(body: { item.audioMix != nil }) { return }
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            // Chaque branchement a son propre état de filtres (deux morceaux enchaînés ne se mélangent pas).
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passRetained(TapState(processor: self)).toOpaque()),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                let s = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                s.prepare(format)
                s.processor.prepare(format)
            },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let s = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                s.processor.process(UnsafeMutableAudioBufferListPointer(buffers), frames: Int(framesOut.pointee), state: s)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
              let tap else {
            Unmanaged<TapState>.fromOpaque(callbacks.clientInfo!).release()
            return
        }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        await MainActor.run { item.audioMix = mix }
    }

    /// Lit le gain ReplayGain du fichier (album de préférence), en multiplicateur.
    static func replayGain(of asset: AVAsset) async -> Float? {
        guard let items = try? await asset.load(.metadata) else { return nil }
        var album: Float?, track: Float?
        for m in items {
            let key = (m.identifier?.rawValue ?? (m.key as? String) ?? "").lowercased()
            guard key.contains("replaygain") else { continue }
            let raw = (try? await m.load(.stringValue)) ?? ""
            let number = raw.replacingOccurrences(of: "dB", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
            guard let db = Float(number) else { continue }
            if key.contains("album_gain") { album = db } else if key.contains("track_gain") { track = db }
        }
        guard let db = album ?? track else { return nil }
        return pow(10, db / 20)
    }
}

// MARK: Égaliseur 10 bandes

/// État d'un branchement : format du son et filtres de l'égaliseur (un jeu par canal).
/// Tout est alloué à la création : le fil audio n'alloue jamais de mémoire.
fileprivate final class TapState {
    static let maxChannels = 8
    /// Fréquences centrales des 10 bandes (Hz), une par octave.
    static let frequencies: [Float] = [31, 62, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]

    let processor: AudioProcessor
    var sampleRate: Float = 44_100
    var isFloat = true
    var version = -1
    var eqOn = false
    var needsCoefficients = true
    var preamp: Float = 1
    let gains = UnsafeMutablePointer<Float>.allocate(capacity: AudioProcessor.eqBandCount)
    /// Coefficients b0, b1, b2, a1, a2 de chaque bande.
    private let coeffs = UnsafeMutablePointer<Float>.allocate(capacity: AudioProcessor.eqBandCount * 5)
    private let used = UnsafeMutablePointer<Bool>.allocate(capacity: AudioProcessor.eqBandCount)
    /// Mémoire des filtres (z1, z2) par canal et par bande.
    private let memory = UnsafeMutablePointer<Float>.allocate(capacity: TapState.maxChannels * AudioProcessor.eqBandCount * 2)

    init(processor: AudioProcessor) {
        self.processor = processor
        gains.initialize(repeating: 0, count: AudioProcessor.eqBandCount)
        coeffs.initialize(repeating: 0, count: AudioProcessor.eqBandCount * 5)
        used.initialize(repeating: false, count: AudioProcessor.eqBandCount)
        memory.initialize(repeating: 0, count: TapState.maxChannels * AudioProcessor.eqBandCount * 2)
    }

    deinit {
        gains.deallocate(); coeffs.deallocate(); used.deallocate(); memory.deallocate()
    }

    func prepare(_ format: UnsafePointer<AudioStreamBasicDescription>) {
        let rate = format.pointee.mSampleRate
        sampleRate = rate > 0 ? Float(rate) : 44_100
        isFloat = format.pointee.mFormatFlags & kAudioFormatFlagIsFloat != 0
        needsCoefficients = true
    }

    /// Filtres en cloche (formules RBJ), largeur d'une octave.
    func updateCoefficients() {
        needsCoefficients = false
        var maxBoost: Float = 0
        let q: Float = 1.41
        for b in 0..<AudioProcessor.eqBandCount {
            let g = gains[b]
            let f = TapState.frequencies[b]
            guard abs(g) >= 0.05, f < sampleRate * 0.45 else { used[b] = false; continue }
            maxBoost = max(maxBoost, g)
            let a = powf(10, g / 40)
            let w0 = 2 * Float.pi * f / sampleRate
            let alpha = sinf(w0) / (2 * q)
            let cosw = cosf(w0)
            let a0 = 1 + alpha / a
            let c = coeffs + b * 5
            c[0] = (1 + alpha * a) / a0
            c[1] = (-2 * cosw) / a0
            c[2] = (1 - alpha * a) / a0
            c[3] = (-2 * cosw) / a0
            c[4] = (1 - alpha / a) / a0
            used[b] = true
        }
        // Pré-atténuation : les bandes remontées ne font pas saturer le son.
        preamp = powf(10, -maxBoost * 0.75 / 20)
    }

    /// Passe chaque canal dans les 10 filtres (gère les sons entrelacés ou non).
    func equalize(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        var channelBase = 0
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let chans = max(1, Int(buffer.mNumberChannels))
            let count = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / chans)
            for ch in 0..<chans {
                let channel = min(channelBase + ch, TapState.maxChannels - 1)
                for b in 0..<AudioProcessor.eqBandCount where used[b] {
                    let c = coeffs + b * 5
                    let (b0, b1, b2, a1, a2) = (c[0], c[1], c[2], c[3], c[4])
                    let m = memory + (channel * AudioProcessor.eqBandCount + b) * 2
                    var z1 = m[0], z2 = m[1]
                    var i = ch
                    for _ in 0..<count {
                        let x = data[i]
                        let y = b0 * x + z1
                        z1 = b1 * x - a1 * y + z2
                        z2 = b2 * x - a2 * y
                        data[i] = y
                        i += chans
                    }
                    // Évite les nombres minuscules (dénormaux) qui ralentissent le calcul.
                    m[0] = abs(z1) < 1e-15 ? 0 : z1
                    m[1] = abs(z2) < 1e-15 ? 0 : z2
                }
            }
            channelBase += chans
        }
    }
}
