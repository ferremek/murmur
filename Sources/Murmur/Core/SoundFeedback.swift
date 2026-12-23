import Foundation
import AVFoundation

/// Synthesizes whisper-quiet, warm, organic tactile audio cues (no harsh system alert sounds).
@MainActor
public final class SoundFeedback {
    public static let shared = SoundFeedback()

    private var players: [String: AVAudioPlayer] = [:]

    private init() {
        prepareTones()
    }

    public func playStart(enabled: Bool) {
        guard enabled else { return }
        play(key: "start")
    }

    public func playLock(enabled: Bool) {
        guard enabled else { return }
        play(key: "lock")
    }

    public func playStop(enabled: Bool) {
        guard enabled else { return }
        play(key: "stop")
    }

    public func playSuccess(enabled: Bool) {
        guard enabled else { return }
        play(key: "success")
    }

    public func playCancel(enabled: Bool) {
        guard enabled else { return }
        play(key: "cancel")
    }

    private func play(key: String) {
        guard let player = players[key] else { return }
        player.currentTime = 0
        player.play()
    }

    private func prepareTones() {
        // Gentle rising warm tactile pop
        players["start"] = makePlayer(notes: [(freq: 520, start: 0.0, dur: 0.055, amp: 0.09), (freq: 680, start: 0.028, dur: 0.065, amp: 0.08)])
        // Crisp upward two-note hands-free lock
        players["lock"] = makePlayer(notes: [(freq: 660, start: 0.0, dur: 0.055, amp: 0.09), (freq: 880, start: 0.06, dur: 0.085, amp: 0.10)])
        // Soft descending release pop
        players["stop"] = makePlayer(notes: [(freq: 540, start: 0.0, dur: 0.055, amp: 0.075), (freq: 410, start: 0.025, dur: 0.065, amp: 0.065)])
        // Subtle glassy confirmation sparkle
        players["success"] = makePlayer(notes: [(freq: 784, start: 0.0, dur: 0.06, amp: 0.07), (freq: 1046.5, start: 0.045, dur: 0.09, amp: 0.07)])
        // Low muted thud for cancel
        players["cancel"] = makePlayer(notes: [(freq: 300, start: 0.0, dur: 0.075, amp: 0.07)])
    }

    private func makePlayer(notes: [(freq: Double, start: Double, dur: Double, amp: Double)]) -> AVAudioPlayer? {
        let sampleRate = 44_100.0
        let totalDuration = (notes.map { $0.start + $0.dur }.max() ?? 0.1) + 0.02
        let sampleCount = Int(totalDuration * sampleRate)
        var samples = [Float](repeating: 0, count: sampleCount)

        for note in notes {
            let startIdx = Int(note.start * sampleRate)
            let count = Int(note.dur * sampleRate)
            for i in 0..<count {
                let idx = startIdx + i
                guard idx < sampleCount else { break }
                let t = Double(i) / sampleRate
                let progress = Double(i) / Double(max(1, count))
                // Smooth raised-cosine envelope so there are zero clicks
                let env = sin(progress * .pi)
                let wave = sin(2.0 * .pi * note.freq * t) * 0.85 + sin(4.0 * .pi * note.freq * t) * 0.15
                samples[idx] += Float(wave * env * note.amp)
            }
        }

        var pcm16 = Data(capacity: sampleCount * 2)
        for s in samples {
            let clamped = max(-1.0, min(1.0, s))
            var int16 = Int16(clamped * 32767.0).littleEndian
            Swift.withUnsafeBytes(of: &int16) { pcm16.append(contentsOf: $0) }
        }

        let wav = WAVEncoder.encode(pcm16MonoData: pcm16, sampleRate: UInt32(sampleRate))
        let player = try? AVAudioPlayer(data: wav)
        player?.prepareToPlay()
        return player
    }
}
