package com.example.ana.listener

/** Cuts a stream of audio chunks into utterances. */
class Segmenter {
    sealed interface Event {
        data object Started : Event

        /** Speech ended. [samples] is null if it was too short or too long to be for Ana. */
        class Ended(val samples: FloatArray?) : Event
    }

    private val before = ArrayDeque<FloatArray>()
    private val speech = ArrayList<FloatArray>()
    private var talking = false
    private var voiced = 0
    private var silent = 0
    private var waitingForGap = false

    /** Starts over, ignoring speech already under way: half a word is no use. */
    fun resumeAtGap() {
        reset()
        waitingForGap = true
    }

    fun reset() {
        before.clear()
        speech.clear()
        talking = false
        voiced = 0
        silent = 0
    }

    fun add(chunk: FloatArray, probability: Float): Event? {
        if (!talking) {
            before.addLast(chunk)
            if (before.size > LEAD_IN) before.removeFirst()
            if (waitingForGap) {
                silent = if (probability < STOP) silent + 1 else 0
                if (silent < GAP) return null
                waitingForGap = false
            }
            if (probability < START) return null
            talking = true
            speech.addAll(before)
            before.clear()
            voiced = 1
            silent = 0
            return Event.Started
        }
        // Past the limit it is conversation: wait for it to end, keeping nothing.
        if (speech.size <= LONGEST) speech.add(chunk)
        if (probability >= STOP) {
            voiced++
            silent = 0
            return null
        }
        if (++silent < PAUSE) return null
        val usable = voiced >= SHORTEST && speech.size <= LONGEST
        val kept = speech.dropLast(PAUSE - LEAD_OUT)
        val utterance = if (usable) FloatArray(kept.size * SpeechModel.CHUNK) {
            kept[it / SpeechModel.CHUNK][it % SpeechModel.CHUNK]
        } else null
        reset()
        return Event.Ended(utterance)
    }

    /** Durations are in chunks of 32 ms. */
    companion object {
        const val START = 0.5f
        const val STOP = 0.35f
        const val LEAD_IN = 10
        const val LEAD_OUT = 9
        const val PAUSE = 18 // 0.6 s: long enough to breathe before "...mean?"
        const val GAP = 6
        const val SHORTEST = 4
        const val LONGEST = 500 // 16 s: time to spell a long word
    }
}
