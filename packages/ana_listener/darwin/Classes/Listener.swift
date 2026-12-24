import AVFoundation
import os
#if os(iOS)
import UIKit
#endif

/// About the microphone only. What is heard stays out of the log.
private let log = Logger(subsystem: "ana.listener", category: "microphone")

/// Listens for as long as it runs, including with the screen locked.
/// The Apple counterpart of ListeningService.kt.
///
/// Nothing is recorded or sent anywhere: audio lives in memory until the
/// utterance it belongs to has been transcribed.
final class Listener {
    /// Receives events on the main thread.
    var onEvent: (([String: Any?]) -> Void)?

    private let models: URL

    /// Opens and closes the microphone, which can take a moment.
    private let control = DispatchQueue(label: "ana.microphone", qos: .userInitiated)

    /// Makes sense of what the microphone delivers.
    private let hearing = DispatchQueue(
        label: "ana.hearing", qos: .userInitiated, autoreleaseFrequency: .workItem
    )

    // Used on `control` only.
    private var microphone: Microphone?
    /// Loading takes a second or so, so the model outlives a pause.
    private var model: SpeechModel?

    /// Given up when the microphone won't work with it. Without it Ana is
    /// harder to interrupt, but fine otherwise.
    private var echoCancelling = true

    /// How often in a row the microphone went without a sound.
    private var failures = 0

    /// Something more important, such as a phone call, has the microphone.
    private var interrupted = false

    /// Keeps a Mac awake, though not its screen.
    private var activity: NSObjectProtocol?

    private struct Shared {
        var wanted = false
        var muted = false
        /// Audio from before the last change of `muted` is of no use.
        var era = 0
        /// How many of the last utterances to transcribe again with the next one.
        var keep = 0
    }

    private let lock = NSLock()
    private var shared = Shared()
    private func locked<T>(_ body: (inout Shared) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&shared)
    }

    init(models: URL) {
        self.models = models
        #if os(iOS)
        // iOS takes the microphone away for phone calls and Siri. If it isn't
        // given back afterwards, the next chance is when Ana is opened again.
        for name in [
            AVAudioSession.interruptionNotification,
            AVAudioSession.mediaServicesWereResetNotification,
            UIApplication.didBecomeActiveNotification,
        ] {
            NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: nil
            ) { [weak self] note in
                let kind = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                self?.control.async {
                    self?.interrupted = kind == AVAudioSession.InterruptionType.began.rawValue
                    self?.failures = 0
                    self?.recover()
                }
            }
        }
        // Headphones need another kind of microphone than the speaker does.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
        ) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init)
            guard reason == .newDeviceAvailable || reason == .oldDeviceUnavailable else { return }
            self?.control.async {
                guard let self, let microphone = self.microphone else { return }
                microphone.close()
                self.recover()
            }
        }
        #endif
    }

    // MARK: - From the main thread

    func start() {
        locked { $0.wanted = true }
        control.async { [self] in
            guard locked({ $0.wanted }) else { return }
            do {
                if model == nil { model = try SpeechModel(folder: models) }
                guard locked({ $0.wanted }) else { return }
                if microphone == nil {
                    failures = 0
                    echoCancelling = true
                    try open()
                }
                emit(["type": "ready"])
            } catch {
                fail("The microphone isn't available", error)
            }
        }
    }

    func stop() {
        locked { $0.wanted = false }
        control.async { [self] in
            guard !locked({ $0.wanted }) else { return }
            close()
        }
    }

    func mute(_ muted: Bool) {
        let changed = locked { shared in
            guard shared.muted != muted else { return false }
            shared.muted = muted
            shared.era += 1
            return true
        }
        if changed { control.async { [self] in microphone?.cancelsEcho = locked { $0.muted } } }
    }

    func keep(_ utterances: Int) { locked { $0.keep = utterances } }

    // MARK: - On `control`

    private func open() throws {
        guard let model else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Listening through Bluetooth headphones would turn everything they
        // play into a phone call, so the device's own microphone it is.
        try session.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
        )
        try session.setActive(true)
        // With echo cancelling iOS would play through the speaker instead. It
        // isn't needed either: what's in someone's ears makes no echo.
        let useful = !session.currentRoute.outputs.contains { $0.portType == .bluetoothA2DP }
        #else
        let useful = true
        #endif
        var cancelling = useful && echoCancelling
        do {
            microphone = try makeMicrophone(model, echoCancelling: cancelling)
        } catch where cancelling {
            log.notice("Ana: no echo cancelling: \(error, privacy: .public)")
            echoCancelling = false
            cancelling = false
            microphone = try makeMicrophone(model, echoCancelling: false)
        }
        log.notice("Ana: listening, echo cancelling: \(cancelling, privacy: .public)")
        #if os(iOS)
        let route = session.currentRoute
        let ports = (route.inputs + route.outputs).map(\.portType.rawValue).joined(separator: " > ")
        log.notice("Ana: \(ports, privacy: .public) at \(session.sampleRate, privacy: .public) Hz")
        #endif
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiated, reason: "Listening for words"
            )
        }
    }

    private func makeMicrophone(
        _ model: SpeechModel, echoCancelling: Bool
    ) throws -> Microphone {
        let ears = Hearing(model: model, listener: self)
        let microphone = try Microphone(
            echoCancelling: echoCancelling,
            onSamples: { [weak self] samples in
                guard let self else { return }
                let (muted, era) = locked { ($0.muted, $0.era) }
                hearing.async { ears.take(samples, muted: muted, era: era) }
            },
            onDisconnect: { [weak self] in
                self?.control.async { self?.recover() }
            }
        )
        microphone.cancelsEcho = locked { $0.muted }
        return microphone
    }

    private func close() {
        microphone?.close()
        microphone = nil
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// Opens the microphone again if it was lost while still wanted.
    private func recover() {
        guard locked({ $0.wanted }), !interrupted, model != nil, microphone?.isRunning != true
        else { return }
        failures = microphone?.hasDelivered == true ? 0 : failures + 1
        microphone?.close()
        microphone = nil
        if failures >= 3 { echoCancelling = false }
        do {
            if failures >= 8 { throw Microphone.Failure.didNotStart }
            try open()
        } catch {
            if failures < 8 {
                control.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.recover() }
                return
            }
            #if os(iOS)
            // In the background iOS may well say no. Try again when Ana is back.
            DispatchQueue.main.async { [self] in
                guard UIApplication.shared.applicationState == .active else { return }
                fail("The microphone was disconnected", error)
            }
            #else
            fail("The microphone was disconnected", error)
            #endif
        }
    }

    private func fail(_ message: String, _ error: Error) {
        log.notice("Ana: \(message, privacy: .public): \(error, privacy: .public)")
        locked { $0.wanted = false }
        control.async { [self] in close() }
        emit(["type": "error", "message": message])
    }

    private func emit(_ event: [String: Any?]) {
        DispatchQueue.main.async { [weak self] in self?.onEvent?(event) }
    }

    // MARK: - On `hearing`

    /// One stretch of listening, for as long as the same microphone is open.
    private final class Hearing {
        private let model: SpeechModel
        private unowned let listener: Listener
        private var segmenter = Segmenter()
        private var interruptions = Interruptions()
        /// Less than a chunk.
        private var rest: [Float] = []
        /// The last utterance, with those it was joined to.
        private var recent: [[Float]] = []
        private var era: Int?
        private var failed = false

        init(model: SpeechModel, listener: Listener) {
            (self.model, self.listener) = (model, listener)
        }

        private func isCurrent() -> Bool {
            listener.locked { $0.wanted && $0.era == era }
        }

        func take(_ samples: [Float], muted: Bool, era: Int) {
            guard !failed, listener.locked({ $0.wanted && $0.era == era }) else { return }
            if self.era != era {
                let first = self.era == nil
                self.era = era
                rest = []
                recent = []
                interruptions = Interruptions()
                segmenter = Segmenter()
                if !first { segmenter.resumeAtGap() }
                model.resetVad()
            }
            rest += samples
            do {
                while rest.count >= SpeechModel.chunk {
                    let chunk = Array(rest.prefix(SpeechModel.chunk))
                    rest.removeFirst(SpeechModel.chunk)
                    try hear(chunk, muted: muted)
                }
            } catch {
                failed = true
                listener.fail("Listening stopped unexpectedly", error)
            }
        }

        private func hear(_ chunk: [Float], muted: Bool) throws {
            let probability = try model.speechProbability(chunk)
            if muted {
                // Ana must not answer herself, only notice being told to stop.
                guard let window = interruptions.add(chunk, probability: probability) else { return }
                let started = DispatchTime.now().uptimeNanoseconds
                let logProbs = try model.transcribe(window)
                let took = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
                interruptions.checked(milliseconds: Int(took))
                if isCurrent() { listener.emit(["type": "overheard", "logProbs": logProbs]) }
                return
            }
            let energy = chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)
            listener.emit(["type": "level", "value": Double(energy.squareRoot())])

            switch segmenter.add(chunk, probability: probability) {
            case .started:
                listener.emit(["type": "started"])
            case .ended(let samples):
                var logProbs: [Float]?
                var joined: [Float]?
                if let samples {
                    let earlier = recent.suffix(listener.locked { $0.keep })
                    recent = earlier + [samples]
                    // All of them, unless Ana says otherwise before the next one ends.
                    listener.keep(recent.count)
                    logProbs = try model.transcribe(samples)
                    if !earlier.isEmpty, recent.reduce(0, { $0 + $1.count }) <= Self.longestJoined {
                        joined = try model.transcribe(Array(recent.joined()))
                    }
                }
                model.resetVad()
                if isCurrent() {
                    listener.emit(["type": "ended", "logProbs": logProbs, "joined": joined])
                }
            case nil:
                break
            }
        }

        private static let longestJoined = Int(Resampler.rate) * 24
    }
}
