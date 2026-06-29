import AVFoundation

/// Synthesizes a short "삐-삐" two-tone alert and nags on a repeating timer while
/// bad posture persists. Pure sine synthesis — no audio files to bundle.
final class Beeper {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let buffer: AVAudioPCMBuffer
    private var timer: Timer?

    /// Seconds between repeated nags while the turtle is out.
    private let repeatInterval: TimeInterval = 1.8

    init() {
        let sampleRate = 44100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!

        // Two 1kHz beeps (0.10s each) split by a 0.07s gap → "삐-삐".
        let beep = 0.10, gap = 0.07
        let total = beep + gap + beep
        let frames = AVAudioFrameCount(sampleRate * total)
        buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames

        let freq = 1000.0, amp: Float = 0.32
        let fade = Int(sampleRate * 0.005)   // 5ms fade in/out to kill clicks
        let beepFrames = Int(sampleRate * beep)
        let gapFrames = Int(sampleRate * gap)
        let samples = buffer.floatChannelData![0]

        for i in 0..<Int(frames) {
            // Which beep window are we in?
            let inFirst = i < beepFrames
            let inSecond = i >= beepFrames + gapFrames
            guard inFirst || inSecond else { samples[i] = 0; continue }

            let local = inFirst ? i : i - (beepFrames + gapFrames)
            var env: Float = 1
            if local < fade { env = Float(local) / Float(fade) }
            else if local > beepFrames - fade { env = Float(beepFrames - local) / Float(fade) }

            let phase = 2.0 * Double.pi * freq * Double(local) / sampleRate
            samples[i] = Float(sin(phase)) * amp * max(0, env)
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    /// Beep immediately and keep nagging until `stop()`.
    func start() {
        beepOnce()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: repeatInterval, repeats: true) { [weak self] _ in
            self?.beepOnce()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func beepOnce() {
        if !engine.isRunning { try? engine.start() }
        node.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !node.isPlaying { node.play() }
    }
}
