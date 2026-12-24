package com.example.ana.listener

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import kotlin.math.max

/**
 * An open microphone.
 *
 * With [cancelEcho], the phone subtracts what its own speaker is playing. That
 * also distorts voices a little, so it is only for while Ana is talking.
 */
@SuppressLint("MissingPermission") // Checked by ListeningService.
class Microphone(cancelEcho: Boolean) : AutoCloseable {
    private val record: AudioRecord
    private var canceler: AcousticEchoCanceler? = null

    init {
        val smallest = AudioRecord.getMinBufferSize(
            RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        )
        // Four seconds, so nothing is lost while an utterance is transcribed.
        record = AudioRecord(
            if (cancelEcho) MediaRecorder.AudioSource.VOICE_COMMUNICATION
            else MediaRecorder.AudioSource.VOICE_RECOGNITION,
            RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
            max(smallest, RATE * 2 * 4),
        )
        try {
            check(record.state == AudioRecord.STATE_INITIALIZED) { "No microphone" }
            if (cancelEcho && AcousticEchoCanceler.isAvailable()) {
                canceler = AcousticEchoCanceler.create(record.audioSessionId)?.apply { enabled = true }
            }
            record.startRecording()
            check(record.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "Microphone busy" }
        } catch (e: RuntimeException) {
            close()
            throw e
        }
    }

    /** Fills [pcm], or returns false if the microphone is gone. */
    fun read(pcm: ShortArray): Boolean {
        var filled = 0
        while (filled < pcm.size) {
            val read = record.read(pcm, filled, pcm.size - filled)
            if (read <= 0) return false
            filled += read
        }
        return true
    }

    override fun close() {
        canceler?.release()
        record.release()
    }

    companion object {
        const val RATE = 16000
    }
}
