import AVFoundation
import MediaToolbox

/// Traitement du son en direct, branché sur chaque morceau ou épisode :
/// gain ReplayGain (volume harmonisé), voix renforcée et repérage des silences.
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

    fileprivate func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard isFloat, frames > 0 else { return }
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

    /// Ajoute le traitement à un morceau ou un épisode. Sans effet sur les radios (flux HLS non pris en charge).
    func attach(to item: AVPlayerItem) async {
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: nil,
            prepare: { tap, _, format in
                let p = Unmanaged<AudioProcessor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                p.prepare(format)
            },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let p = Unmanaged<AudioProcessor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                p.process(UnsafeMutableAudioBufferListPointer(buffers), frames: Int(framesOut.pointee))
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
              let tap else { return }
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
