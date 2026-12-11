import AVFoundation

/// Toca o áudio gerado pelo motor (FluidSynth) com AVAudioEngine.
final class AudioPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private(set) var isPlaying = false
    var onFinish: (() -> Void)?

    init() {
        engine.attach(node)
    }

    func play(_ audio: MSRPlaybackAudioData) throws {
        stop()
        let channels = AVAudioChannelCount(max(1, audio.channelCount))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(audio.sampleRate), channels: channels) else { return }
        let interleaved = audio.interleavedFloat32Samples
        let frameCount = AVAudioFrameCount(interleaved.count / MemoryLayout<Float>.size / Int(channels))
        guard frameCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
        buffer.frameLength = frameCount
        interleaved.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Float.self)
            for ch in 0..<Int(channels) {
                guard let dst = buffer.floatChannelData?[ch] else { continue }
                for f in 0..<Int(frameCount) {
                    dst[f] = src[f * Int(channels) + ch]
                }
            }
        }

        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try AVAudioSession.sharedInstance().setActive(true)
        engine.disconnectNodeOutput(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        if !engine.isRunning { try engine.start() }
        node.scheduleBuffer(buffer, at: nil, options: []) { [weak self] in
            DispatchQueue.main.async {
                self?.isPlaying = false
                self?.onFinish?()
            }
        }
        node.play()
        isPlaying = true
    }

    func stop() {
        if isPlaying || node.isPlaying { node.stop() }
        isPlaying = false
    }
}
