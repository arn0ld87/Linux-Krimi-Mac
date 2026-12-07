import AVFoundation
import SwiftUI

/// Short cues and a quiet room tone. Every sound is computed; the app ships no sound files for them.
final class GameSound {
    static let shared = GameSound()
    static let enabledKey = "soundEnabled"

    enum Cue: CaseIterable {
        case tap, printer, evidence, track, solved, title
    }

    private var players: [Cue: AVAudioPlayer] = [:]
    private var ambience: AVAudioPlayer?
    private var sessionReady = false

    private var enabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func play(_ cue: Cue) {
        guard enabled else { return }
        prepareSession()
        if players[cue] == nil {
            players[cue] = try? AVAudioPlayer(data: Self.wave(for: cue))
            players[cue]?.volume = cue == .title || cue == .solved ? 0.6 : 0.4
        }
        players[cue]?.currentTime = 0
        players[cue]?.play()
    }

    /// The server room's hum; it only runs while the room is on screen.
    func setAmbience(_ on: Bool) {
        guard on, enabled else {
            ambience?.stop()
            return
        }
        prepareSession()
        if ambience == nil {
            ambience = try? AVAudioPlayer(data: Self.roomTone())
            ambience?.numberOfLoops = -1
            ambience?.volume = 0.16
        }
        ambience?.play()
    }

    private func prepareSession() {
        guard !sessionReady else { return }
        sessionReady = true
        #if os(iOS)
        // Respects the silent switch and leaves other apps' audio running.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        #endif
    }

    // MARK: Synthesis

    private static let sampleRate = 44_100.0

    private static func wave(for cue: Cue) -> Data {
        switch cue {
        case .tap:
            return wav(duration: 0.06) { t in sin(2 * .pi * 880 * t) * exp(-t * 70) * 0.5 }
        case .printer:
            var seed: UInt32 = 7
            return wav(duration: 0.07) { t in
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Double(seed >> 16) / 32_768 - 1
                return (noise * 0.35 + sin(2 * .pi * 1_900 * t) * 0.2) * exp(-t * 55)
            }
        case .evidence:
            return notes([660, 990], each: 0.11, decay: 14)
        case .track:
            return notes([523.25, 659.25, 783.99], each: 0.13, decay: 10)
        case .solved:
            return notes([523.25, 659.25, 783.99, 1_046.5], each: 0.16, decay: 4.5, tail: 0.7)
        case .title:
            return wav(duration: 1.6) { t in
                (sin(2 * .pi * 55 * t) * 0.6 + sin(2 * .pi * 110 * t) * 0.25) * exp(-t * 2.6) * min(1, t * 200)
            }
        }
    }

    private static func notes(_ frequencies: [Double], each: Double, decay: Double, tail: Double = 0.12) -> Data {
        wav(duration: Double(frequencies.count) * each + tail) { t in
            var value = 0.0
            for (index, frequency) in frequencies.enumerated() {
                let local = t - Double(index) * each
                guard local >= 0 else { continue }
                value += sin(2 * .pi * frequency * local) * exp(-local * decay) * min(1, local * 400)
            }
            return value * 0.32
        }
    }

    private static func roomTone() -> Data {
        let length = 4.0
        let overlap = 0.5
        var seed: UInt32 = 42
        var low = 0.0
        var noise: [Double] = []
        for _ in 0..<Int((length + overlap) * sampleRate) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            low += ((Double(seed >> 16) / 32_768 - 1) - low) * 0.02
            noise.append(low)
        }
        let overlapSamples = Int(overlap * sampleRate)
        let loopSamples = Int(length * sampleRate)
        return wav(duration: length) { t in
            let index = min(Int(t * sampleRate), loopSamples - 1)
            var air = noise[index]
            // Blend the tail into the head so the loop has no seam.
            if index < overlapSamples {
                let mix = Double(index) / Double(overlapSamples)
                air = air * mix + noise[loopSamples + index] * (1 - mix)
            }
            return air * 1.6 + sin(2 * .pi * 50 * t) * 0.10 + sin(2 * .pi * 100 * t) * 0.04
        }
    }

    /// 16-bit mono WAV from a function of time.
    private static func wav(duration: Double, _ sample: (Double) -> Double) -> Data {
        let count = Int(duration * sampleRate)
        var data = Data(capacity: 44 + count * 2)
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + count * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(count * 2))
        for index in 0..<count {
            let value = max(-1, min(1, sample(Double(index) / sampleRate)))
            append(Int16(value * 32_000))
        }
        return data
    }
}

/// Intro on launch, the server room as the hub, and feedback when the case moves forward.
struct GameShell: ViewModifier {
    @Bindable var model: AppModel
    @AppStorage(GameSound.enabledKey) private var feedbackEnabled = true
    @State private var showIntro = !(SelfTest.requested || Snapshot.requested)
    @State private var successes = 0

    private struct Progress: Equatable {
        let episode: Int
        let validated: Int
        let tracks: Int
        let solved: Bool
    }

    private var progress: Progress {
        Progress(episode: model.episode.id,
                 validated: model.state.evidences.filter(\.validated).count,
                 tracks: model.state.completedTracks,
                 solved: model.state.solved)
    }

    func body(content: Content) -> some View {
        content
            .environment(model)
            .onChange(of: progress) { old, new in
                guard old.episode == new.episode else { return }
                if new.solved && !old.solved {
                    GameSound.shared.play(.solved)
                } else if new.tracks > old.tracks {
                    GameSound.shared.play(.track)
                } else if new.validated > old.validated {
                    GameSound.shared.play(.evidence)
                } else {
                    return
                }
                successes += 1
            }
            .sensoryFeedback(trigger: successes) { _, _ in feedbackEnabled ? .success : nil }
            #if os(iOS)
            .fullScreenCover(isPresented: $model.showingZentrale) {
                ZentraleView(model: model)
            }
            #else
            .sheet(isPresented: $model.showingZentrale) {
                ZentraleView(model: model)
                    .frame(width: 880, height: 640) // grid: ok Fenstergröße der Zentrale
            }
            #endif
            .overlay {
                if showIntro {
                    IntroView {
                        withAnimation(.easeOut(duration: 0.4)) { showIntro = false }
                        model.showingZentrale = true
                    }
                    .transition(.opacity)
                }
            }
    }
}
