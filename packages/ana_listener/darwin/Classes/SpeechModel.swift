import Foundation

/// Detects speech, and turns an utterance into per-frame token probabilities.
/// Mirrors SpeechModel.kt.
final class SpeechModel {
    static let chunk = 512
    private static let silence = [Float](repeating: 0, count: 128)

    private let vad: OnnxModel
    private let speech: OnnxModel

    private var h = silence
    private var c = silence

    /// `folder` holds vad.onnx and speech.onnx.
    init(folder: URL) throws {
        vad = try OnnxModel(path: folder.appendingPathComponent("vad.onnx").path, threads: 1)
        speech = try OnnxModel(path: folder.appendingPathComponent("speech.onnx").path, threads: 4)
    }

    func resetVad() {
        h = Self.silence
        c = Self.silence
    }

    /// The probability that `chunk` samples contain speech.
    func speechProbability(_ samples: [Float]) throws -> Float {
        let out = try vad.run([
            "x": OnnxTensor(floats: Self.data(samples), shape: [1, Self.chunk as NSNumber]),
            "h": OnnxTensor(floats: Self.data(h), shape: [2, 1, 64]),
            "c": OnnxTensor(floats: Self.data(c), shape: [2, 1, 64]),
        ])
        h = Self.floats(out[1])
        c = Self.floats(out[2])
        return Self.floats(out[0])[0]
    }

    /// Log probabilities, frames x tokens, flattened.
    func transcribe(_ samples: [Float]) throws -> [Float] {
        let frames = MelSpectrogram.frames(in: samples.count)
        let out = try speech.run([
            "audio_signal": OnnxTensor(
                floats: Self.data(MelSpectrogram.compute(samples)),
                shape: [1, MelSpectrogram.bands as NSNumber, frames as NSNumber]
            ),
            "length": OnnxTensor(
                integers: withUnsafeBytes(of: Int64(frames)) { Data($0) }, shape: [1]
            ),
        ])
        return Self.floats(out[0])
    }

    private static func data(_ values: [Float]) -> Data {
        values.withUnsafeBytes { Data($0) }
    }

    private static func floats(_ data: Data) -> [Float] {
        [Float](unsafeUninitializedCapacity: data.count / 4) { buffer, count in
            count = data.copyBytes(to: buffer) / 4
        }
    }
}
