/// Picks the moments worth checking for "stop" while Ana is talking. Mirrors
/// Interruptions.kt.
struct Interruptions {
    private var window: [[Float]] = []
    private var voiced: [Bool] = []
    private var wait = 0

    /// Returns the last second of audio when it is time to check it.
    mutating func add(_ chunk: [Float], probability: Float) -> [Float]? {
        window.append(chunk)
        voiced.append(probability >= Segmenter.stop)
        if window.count > Self.length {
            window.removeFirst()
            voiced.removeFirst()
        }
        if wait > 0 { wait -= 1 }
        if wait > 0 || window.count < Self.length
            || voiced.filter({ $0 }).count < Segmenter.shortest { return nil }
        wait = Self.every
        return Array(window.joined())
    }

    /// A slow device checks less often, to keep up with the microphone.
    mutating func checked(milliseconds: Int) {
        wait = max(Self.every, milliseconds * 2 / 32)
    }

    // Durations are in chunks of 32 ms.
    static let length = 31
    static let every = 6
}
