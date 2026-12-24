package com.example.ana.listener

import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SpeechPipelineTest {
    private val chunk = FloatArray(SpeechModel.CHUNK)

    private fun resource(name: String) =
        ByteBuffer.wrap(javaClass.getResourceAsStream("/$name")!!.readBytes())
            .order(ByteOrder.LITTLE_ENDIAN)

    /** Adds runs of chunks, each with its probability of being speech. */
    private fun Segmenter.hear(vararg runs: Pair<Int, Float>) =
        runs.flatMap { (count, p) -> (1..count).mapNotNull { add(chunk, p) } }

    /** Returns which of the next 100 chunks lead to a check for "stop". */
    private fun Interruptions.checksWhenHearing(probability: Float) =
        (1..100).filter { add(chunk, probability) != null }

    /** The reference was computed with numpy, on the features the decoder was tuned with. */
    @Test fun `Given a recording, When its spectrogram is computed, Then it matches the reference`() {
        // Given
        val pcm = resource("incredulous.pcm").asShortBuffer()
        val samples = FloatArray(pcm.remaining()) { pcm[it] / 32768f }
        val expected = resource("incredulous.mel").asFloatBuffer()

        // When
        val actual = MelSpectrogram.compute(samples)

        // Then
        assertEquals(expected.remaining(), actual.size)
        for (i in actual.indices) assertEquals("at $i", expected[i], actual[i], 0.02f)
    }

    @Test fun `Given silence, When a word is said, Then it is cut out with a little silence around it`() {
        // Given
        val segmenter = Segmenter()

        // When
        val events = segmenter.hear(30 to 0f, 15 to 0.9f, 30 to 0f)

        // Then
        assertEquals(2, events.size)
        val samples = (events[1] as Segmenter.Event.Ended).samples
        assertNotNull(samples)
        val chunks = Segmenter.LEAD_IN - 1 + 15 + Segmenter.LEAD_OUT
        assertTrue(samples!!.size / SpeechModel.CHUNK in chunks - 1..chunks + 1)
    }

    @Test fun `Given someone is speaking, When they pause briefly, Then it stays one utterance`() {
        // Given
        val segmenter = Segmenter()
        val before = segmenter.hear(15 to 0.9f)

        // When
        val after = segmenter.hear(12 to 0f, 15 to 0.9f, 30 to 0f)

        // Then
        assertEquals(2, (before + after).size)
    }

    @Test fun `Given listening resumes amid speech, When that goes on, Then it is ignored`() {
        // Given
        val segmenter = Segmenter().apply { resumeAtGap() }

        // When
        val events = segmenter.hear(15 to 0.9f, 3 to 0f, 15 to 0.9f, 10 to 0f)

        // Then
        assertTrue(events.isEmpty())
    }

    @Test fun `Given speech was ignored until a gap, When someone speaks again, Then it is noticed`() {
        // Given
        val segmenter = Segmenter().apply { resumeAtGap() }
        segmenter.hear(15 to 0.9f, 3 to 0f, 15 to 0.9f, 10 to 0f)

        // When
        val events = segmenter.hear(15 to 0.9f)

        // Then
        assertEquals(Segmenter.Event.Started, events.single())
    }

    @Test fun `Given silence, When there is a click, Then it is not worth transcribing`() {
        // Given
        val segmenter = Segmenter()

        // When
        val events = segmenter.hear(20 to 0f, 2 to 0.9f, 30 to 0f)

        // Then
        assertNull((events.last() as Segmenter.Event.Ended).samples)
    }

    @Test fun `Given silence, When there is a conversation, Then it is not worth transcribing`() {
        // Given
        val segmenter = Segmenter()

        // When
        val events = segmenter.hear(20 to 0f, 600 to 0.9f, 30 to 0f)

        // Then
        assertNull((events.last() as Segmenter.Event.Ended).samples)
    }

    @Test fun `Given Ana is talking, When nobody else is, Then there are no checks for stop`() {
        // Given
        val interruptions = Interruptions()

        // When
        val checks = interruptions.checksWhenHearing(0.1f)

        // Then
        assertTrue(checks.isEmpty())
    }

    @Test fun `Given Ana is talking, When someone else is too, Then there are regular checks for stop`() {
        // Given
        val interruptions = Interruptions()

        // When
        val checks = interruptions.checksWhenHearing(0.9f)

        // Then
        assertEquals(Interruptions.LENGTH, checks.first())
        assertEquals(Interruptions.EVERY, checks[1] - checks[0])
    }

    @Test fun `Given a slow phone, When a check has taken long, Then the next one waits longer`() {
        // Given
        val interruptions = Interruptions()
        interruptions.checksWhenHearing(0.9f)

        // When
        interruptions.checked(640)

        // Then
        assertEquals(40, interruptions.checksWhenHearing(0.9f).first())
    }
}
