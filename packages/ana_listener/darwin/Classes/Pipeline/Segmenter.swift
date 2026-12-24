/// Cuts a stream of audio chunks into utterances. Mirrors Segmenter.kt.
struct Segmenter {
    enum Event: Equatable {
        case started

        /// Speech ended. The samples are nil if it was too short or too long to be for Ana.
        case ended([Float]?)
    }

    private var before: [[Float]] = []
    private var speech: [[Float]] = []
    private var talking = false
    private var voiced = 0
    private var silent = 0
    private var waitingForGap = false

    /// Starts over, ignoring speech already under way: half a word is no use.
    mutating func resumeAtGap() {
        self = Segmenter()
        waitingForGap = true
    }

    mutating func add(_ chunk: [Float], probability: Float) -> Event? {
        if !talking {
            before.append(chunk)
            if before.count > Self.leadIn { before.removeFirst() }
            if waitingForGap {
                silent = probability < Self.stop ? silent + 1 : 0
                if silent < Self.gap { return nil }
                waitingForGap = false
            }
            if probability < Self.start { return nil }
            talking = true
            speech = before
            before = []
            voiced = 1
            silent = 0
            return .started
        }
        // Past the limit it is conversation: wait for it to end, keeping nothing.
        if speech.count <= Self.longest { speech.append(chunk) }
        if probability >= Self.stop {
            voiced += 1
            silent = 0
            return nil
        }
        silent += 1
        if silent < Self.pause { return nil }
        let usable = voiced >= Self.shortest && speech.count <= Self.longest
        let utterance = usable
            ? Array(speech.dropLast(Self.pause - Self.leadOut).joined())
            : nil
        self = Segmenter()
        return .ended(utterance)
    }

    // Durations are in chunks of 32 ms.
    static let start: Float = 0.5
    static let stop: Float = 0.35
    static let leadIn = 10
    static let leadOut = 9
    static let pause = 18 // 0.6 s: long enough to breathe before "...mean?"
    static let gap = 6
    static let shortest = 4
    static let longest = 500 // 16 s: time to spell a long word
}
