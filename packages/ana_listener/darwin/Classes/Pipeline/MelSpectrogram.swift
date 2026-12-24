import Accelerate
import Foundation

/// The log-mel features the speech model was trained on (NVIDIA NeMo's
/// defaults). Gives the same numbers as MelSpectrogram.kt.
enum MelSpectrogram {
    static let bands = 80
    private static let rate = 16000
    private static let hop = 160
    private static let windowLength = 400
    private static let fft = 512
    private static let bins = fft / 2 + 1

    private static let window: [Float] = (0..<fft).map { i in
        let at = i - (fft - windowLength) / 2
        guard (0..<windowLength).contains(at) else { return 0 }
        return Float(0.5 - 0.5 * cos(2 * .pi * Double(at) / Double(windowLength - 1)))
    }

    /// `bands` rows of `bins` columns.
    private static let filters: [Float] = {
        let top = toMel(Double(rate) / 2)
        let edges = (0..<bands + 2).map { toHertz(top * Double($0) / Double(bands + 1)) }
        return (0..<bands).flatMap { band -> [Float] in
            let (low, mid, high) = (edges[band], edges[band + 1], edges[band + 2])
            return (0..<bins).map { bin in
                let f = Double(bin * rate) / 2 / Double(bins - 1)
                let height = max(0, min((f - low) / (mid - low), (high - f) / (high - mid)))
                return Float(height * 2 / (high - low))
            }
        }
    }()

    private static func toMel(_ hz: Double) -> Double {
        hz < 1000 ? hz * 3 / 200 : 15 + log(hz / 1000) * 27 / log(6.4)
    }

    private static func toHertz(_ mel: Double) -> Double {
        mel < 15 ? mel * 200 / 3 : 1000 * exp((mel - 15) * log(6.4) / 27)
    }

    private static let transform = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fft), .FORWARD)!

    static func frames(in samples: Int) -> Int { 1 + samples / hop }

    /// Returns `bands` rows of `frames(in:)` columns, flattened.
    static func compute(_ samples: [Float]) -> [Float] {
        let frames = frames(in: samples.count)
        var signal = [Float](repeating: 0, count: samples.count + fft)
        for i in samples.indices {
            signal[fft / 2 + i] = samples[i] - (i > 0 ? 0.97 * samples[i - 1] : 0)
        }

        // `bins` rows of `frames` columns.
        var power = [Float](repeating: 0, count: bins * frames)
        let silence = [Float](repeating: 0, count: fft)
        var frame = silence, re = silence, im = silence
        power.withUnsafeMutableBufferPointer { power in
            for t in 0..<frames {
                signal.withUnsafeBufferPointer {
                    vDSP_vmul($0.baseAddress! + t * hop, 1, window, 1, &frame, 1, vDSP_Length(fft))
                }
                vDSP_DFT_Execute(transform, frame, silence, &re, &im)
                for k in 0..<bins { power[k * frames + t] = re[k] * re[k] + im[k] * im[k] }
            }
        }

        var out = [Float](repeating: 0, count: bands * frames)
        vDSP_mmul(
            filters, 1, power, 1, &out, 1,
            vDSP_Length(bands), vDSP_Length(frames), vDSP_Length(bins)
        )
        out = vForce.log(vDSP.add(5.9604645e-8, out))
        for band in 0..<bands { normalize(&out, band * frames..<(band + 1) * frames) }
        return out
    }

    private static func normalize(_ values: inout [Float], _ row: Range<Int>) {
        let mean = values[row].reduce(0.0) { $0 + Double($1) } / Double(row.count)
        let variance = values[row].reduce(0.0) { $0 + (Double($1) - mean) * (Double($1) - mean) }
        let deviation = (variance / Double(max(1, row.count - 1))).squareRoot() + 1e-5
        for i in row { values[i] = Float((Double(values[i]) - mean) / deviation) }
    }
}
