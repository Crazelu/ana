package com.example.ana.listener

/** Picks the moments worth checking for "stop" while Ana is talking. */
class Interruptions {
    private val window = ArrayDeque<FloatArray>()
    private val voiced = ArrayDeque<Boolean>()
    private var wait = 0

    fun reset() {
        window.clear()
        voiced.clear()
        wait = 0
    }

    /** Returns the last second of audio when it is time to check it. */
    fun add(chunk: FloatArray, probability: Float): FloatArray? {
        window.addLast(chunk)
        voiced.addLast(probability >= Segmenter.STOP)
        if (window.size > LENGTH) {
            window.removeFirst()
            voiced.removeFirst()
        }
        if (wait > 0) wait--
        if (wait > 0 || window.size < LENGTH || voiced.count { it } < Segmenter.SHORTEST) return null
        wait = EVERY
        return FloatArray(LENGTH * SpeechModel.CHUNK) {
            window[it / SpeechModel.CHUNK][it % SpeechModel.CHUNK]
        }
    }

    /** A slow phone checks less often, to keep up with the microphone. */
    fun checked(milliseconds: Long) {
        wait = maxOf(EVERY, (milliseconds * 2 / 32).toInt())
    }

    /** Durations are in chunks of 32 ms. */
    companion object {
        const val LENGTH = 31
        const val EVERY = 6
    }
}
