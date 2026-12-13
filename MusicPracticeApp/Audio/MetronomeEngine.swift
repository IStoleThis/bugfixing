import AVFoundation
import Foundation

final class MetronomeEngine {
    private let engine = AVAudioEngine()
    private let clickPlayer = AVAudioPlayerNode()
    private var clickBuffer: AVAudioPCMBuffer?
    private var timer: DispatchSourceTimer?
    private var isConfigured = false

    var bpm: Int = 80 {
        didSet { if isRunning { restartTimer() } }
    }
    private(set) var isRunning = false
    var onBeat: (() -> Void)?

    init() { configureAudio() }

    func start() {
        guard !isRunning, isConfigured else { return }
        do {
            if !engine.isRunning { try engine.start() }
            clickPlayer.play()
            isRunning = true
            scheduleTimer()
        } catch {
            isRunning = false
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        clickPlayer.stop()
        engine.stop()
        isRunning = false
    }

    private func configureAudio() {
        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return }
        engine.attach(clickPlayer)
        engine.connect(clickPlayer, to: engine.mainMixerNode, format: format)
        let frames = AVAudioFrameCount(format.sampleRate * 0.045)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        for channel in 0..<Int(format.channelCount) {
            guard let data = buffer.floatChannelData?[channel] else { continue }
            for frame in 0..<Int(frames) {
                let envelope = 1.0 - Float(frame) / Float(frames)
                let wave = sin(2.0 * Float.pi * 1100.0 * Float(frame) / Float(format.sampleRate))
                data[frame] = wave * envelope * 0.35
            }
        }
        clickBuffer = buffer
        isConfigured = true
    }

    private func scheduleTimer() {
        guard isConfigured else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        let interval = max(1, 60_000 / max(30, min(240, bpm)))
        source.schedule(deadline: .now(), repeating: .milliseconds(interval), leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in
            guard let self, let buffer = self.clickBuffer else { return }
            self.clickPlayer.scheduleBuffer(buffer, at: nil, options: [])
            self.onBeat?()
        }
        timer = source
        source.resume()
    }

    private func restartTimer() {
        timer?.cancel()
        timer = nil
        scheduleTimer()
    }

    deinit { timer?.cancel() }
}
