import AVFoundation

/// An open microphone, delivering 16 kHz mono samples.
final class Microphone {
    enum Failure: Error { case noInput, didNotStart }

    private let engine = AVAudioEngine()
    private let format: AVAudioFormat
    private var watcher: NSObjectProtocol?

    /// Whether it has ever worked.
    private(set) var hasDelivered = false

    /// `echoCancelling` makes `cancelsEcho` possible. Not every device can.
    ///
    /// `onSamples` is called on an audio thread. `onDisconnect` is called when
    /// the input has changed, such as when headphones are plugged in: this
    /// microphone is of no more use then.
    init(
        echoCancelling: Bool,
        onSamples: @escaping ([Float]) -> Void,
        onDisconnect: @escaping () -> Void
    ) throws {
        let input = engine.inputNode
        if echoCancelling {
            try input.setVoiceProcessingEnabled(true)
            // Ana's own voice counts as "other audio", which is turned down
            // a lot by default.
            if #available(iOS 17, macOS 14, *) {
                input.voiceProcessingOtherAudioDuckingConfiguration =
                    .init(enableAdvancedDucking: false, duckingLevel: .min)
            }
            input.isVoiceProcessingBypassed = true
        }

        format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let resampler = Resampler(from: format.sampleRate) else { throw Failure.noInput }
        if echoCancelling {
            // It runs input and output together, so there has to be an output,
            // and in the same format: left alone, the two can differ.
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: format)
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.hasDelivered = true
            onSamples(resampler.convert(buffer))
        }

        watcher = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            // Starting up causes one of these as well, with nothing lost.
            guard let self, !engine.isRunning || engine.inputNode.outputFormat(forBus: 0) != format
            else { return }
            onDisconnect()
        }
        engine.prepare()
        try engine.start()
        // It doesn't always admit to having failed.
        guard engine.isRunning else {
            close()
            throw Failure.didNotStart
        }
    }

    var isRunning: Bool { engine.isRunning }

    /// Subtracts what this device's own speaker is playing. That also distorts
    /// voices a little, so it is only for while Ana is talking.
    var cancelsEcho = false {
        didSet {
            if engine.inputNode.isVoiceProcessingEnabled {
                engine.inputNode.isVoiceProcessingBypassed = !cancelsEcho
            }
        }
    }

    func close() {
        watcher.map(NotificationCenter.default.removeObserver)
        watcher = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

/// Turns whatever the hardware delivers into 16 kHz mono.
final class Resampler {
    static let rate = 16000.0

    private let source: AVAudioFormat
    private let target: AVAudioFormat
    private let converter: AVAudioConverter

    init?(from rate: Double) {
        guard let source = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let target = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1),
              let converter = AVAudioConverter(from: source, to: target) else { return nil }
        (self.source, self.target, self.converter) = (source, target, converter)
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        // Of several channels, the first is the voice; others may be raw
        // microphones or the echo itself.
        guard buffer.frameLength > 0, let from = buffer.floatChannelData?[0],
              let mono = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: buffer.frameLength),
              let out = AVAudioPCMBuffer(
                  pcmFormat: target,
                  frameCapacity: AVAudioFrameCount(
                      Double(buffer.frameLength) * Self.rate / source.sampleRate) + 64
              )
        else { return [] }
        mono.frameLength = buffer.frameLength
        let step = buffer.stride
        for i in 0..<Int(buffer.frameLength) { mono.floatChannelData![0][i] = from[i * step] }

        var next: AVAudioPCMBuffer? = mono
        converter.convert(to: out, error: nil) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
    }
}
