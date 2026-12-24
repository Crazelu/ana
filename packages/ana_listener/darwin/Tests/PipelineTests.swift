import XCTest
@testable import Pipeline

/// The same checks as SpeechPipelineTest.kt, on the same recording.
final class PipelineTests: XCTestCase {
    private let chunk = [Float](repeating: 0, count: 512)

    private func resource<T>(_ name: String, of type: T.Type) throws -> [T] {
        let package = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in
            url.deletingLastPathComponent()
        }
        let data = try Data(
            contentsOf: package.appendingPathComponent("android/src/test/resources/\(name)")
        )
        return data.withUnsafeBytes { Array($0.bindMemory(to: T.self)) }
    }

    /// Adds runs of chunks, each with its probability of being speech.
    private func feed(_ segmenter: inout Segmenter, _ runs: (Int, Float)...) -> [Segmenter.Event] {
        runs.flatMap { count, p in
            (0..<count).compactMap { _ in segmenter.add(chunk, probability: p) }
        }
    }

    /// Returns which of the next 100 chunks lead to a check for "stop".
    private func checks(_ interruptions: inout Interruptions, hearing p: Float) -> [Int] {
        (1...100).filter { _ in interruptions.add(chunk, probability: p) != nil }
    }

    func test_GivenARecording_WhenItsSpectrogramIsComputed_ThenItMatchesTheReference() throws {
        // Given
        let samples = try resource("incredulous.pcm", of: Int16.self).map { Float($0) / 32768 }
        let expected = try resource("incredulous.mel", of: Float.self)

        // When
        let actual = MelSpectrogram.compute(samples)

        // Then
        XCTAssertEqual(expected.count, actual.count)
        for (e, a) in zip(expected, actual) { XCTAssertEqual(e, a, accuracy: 0.02) }
    }

    func test_GivenSilence_WhenAWordIsSaid_ThenItIsCutOutWithALittleSilenceAroundIt() {
        // Given
        var segmenter = Segmenter()

        // When
        let events = feed(&segmenter, (30, 0), (15, 0.9), (30, 0))

        // Then
        XCTAssertEqual(events.count, 2)
        guard case .ended(let samples?) = events.last else { return XCTFail("no utterance") }
        let chunks = Segmenter.leadIn - 1 + 15 + Segmenter.leadOut
        XCTAssertTrue((chunks - 1...chunks + 1).contains(samples.count / chunk.count))
    }

    func test_GivenSomeoneIsSpeaking_WhenTheyPauseBriefly_ThenItStaysOneUtterance() {
        // Given
        var segmenter = Segmenter()
        let before = feed(&segmenter, (15, 0.9))

        // When
        let after = feed(&segmenter, (12, 0), (15, 0.9), (30, 0))

        // Then
        XCTAssertEqual((before + after).count, 2)
    }

    func test_GivenListeningResumesAmidSpeech_WhenThatGoesOn_ThenItIsIgnored() {
        // Given
        var segmenter = Segmenter()
        segmenter.resumeAtGap()

        // When
        let events = feed(&segmenter, (15, 0.9), (3, 0), (15, 0.9), (10, 0))

        // Then
        XCTAssertEqual(events, [])
    }

    func test_GivenSpeechWasIgnoredUntilAGap_WhenSomeoneSpeaksAgain_ThenItIsNoticed() {
        // Given
        var segmenter = Segmenter()
        segmenter.resumeAtGap()
        _ = feed(&segmenter, (15, 0.9), (3, 0), (15, 0.9), (10, 0))

        // When
        let events = feed(&segmenter, (15, 0.9))

        // Then
        XCTAssertEqual(events, [.started])
    }

    func test_GivenSilence_WhenThereIsAClick_ThenItIsNotWorthTranscribing() {
        // Given
        var segmenter = Segmenter()

        // When
        let events = feed(&segmenter, (20, 0), (2, 0.9), (30, 0))

        // Then
        XCTAssertEqual(events.last, .ended(nil))
    }

    func test_GivenSilence_WhenThereIsAConversation_ThenItIsNotWorthTranscribing() {
        // Given
        var segmenter = Segmenter()

        // When
        let events = feed(&segmenter, (20, 0), (600, 0.9), (30, 0))

        // Then
        XCTAssertEqual(events.last, .ended(nil))
    }

    func test_GivenAnaIsTalking_WhenNobodyElseIs_ThenThereAreNoChecksForStop() {
        // Given
        var interruptions = Interruptions()

        // When
        let checks = checks(&interruptions, hearing: 0.1)

        // Then
        XCTAssertEqual(checks, [])
    }

    func test_GivenAnaIsTalking_WhenSomeoneElseIsToo_ThenThereAreRegularChecksForStop() {
        // Given
        var interruptions = Interruptions()

        // When
        let checks = checks(&interruptions, hearing: 0.9)

        // Then
        XCTAssertEqual(checks[0], Interruptions.length)
        XCTAssertEqual(checks[1] - checks[0], Interruptions.every)
    }

    func test_GivenASlowDevice_WhenACheckHasTakenLong_ThenTheNextOneWaitsLonger() {
        // Given
        var interruptions = Interruptions()
        _ = checks(&interruptions, hearing: 0.9)

        // When
        interruptions.checked(milliseconds: 640)

        // Then
        XCTAssertEqual(checks(&interruptions, hearing: 0.9).first, 40)
    }
}
