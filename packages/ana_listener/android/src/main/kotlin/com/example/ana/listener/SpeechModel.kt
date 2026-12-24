package com.example.ana.listener

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.nio.channels.FileChannel

/** Detects speech, and turns an utterance into per-frame token probabilities. */
class SpeechModel(context: Context) : AutoCloseable {
    private val env = OrtEnvironment.getEnvironment()
    private val vad = session(context, "vad.onnx", threads = 1)
    private val speech = session(context, "speech.onnx", threads = 4)

    private var h = FloatArray(STATE)
    private var c = FloatArray(STATE)

    /** Maps the model straight from the APK, where it is stored uncompressed. */
    private fun session(context: Context, name: String, threads: Int): OrtSession {
        val model: ByteBuffer =
            context.assets.openFd("flutter_assets/assets/speech/$name").use { fd ->
                FileInputStream(fd.fileDescriptor).channel.map(
                    FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.length,
                )
            }
        return OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(threads)
            // Spinning worker threads would drain the battery between words.
            options.addConfigEntry("session.intra_op.allow_spinning", "0")
            env.createSession(model, options)
        }
    }

    fun resetVad() {
        h = FloatArray(STATE)
        c = FloatArray(STATE)
    }

    /** The probability that [CHUNK] samples contain speech. */
    fun speechProbability(chunk: FloatArray): Float {
        val state = longArrayOf(2, 1, 64)
        OnnxTensor.createTensor(env, FloatBuffer.wrap(chunk), longArrayOf(1, CHUNK.toLong())).use { x ->
            OnnxTensor.createTensor(env, FloatBuffer.wrap(h), state).use { h0 ->
                OnnxTensor.createTensor(env, FloatBuffer.wrap(c), state).use { c0 ->
                    vad.run(mapOf("x" to x, "h" to h0, "c" to c0)).use { out ->
                        (out[1] as OnnxTensor).floatBuffer.get(h)
                        (out[2] as OnnxTensor).floatBuffer.get(c)
                        return (out[0] as OnnxTensor).floatBuffer.get(0)
                    }
                }
            }
        }
    }

    /** Log probabilities, frames x tokens, flattened. */
    fun transcribe(samples: FloatArray): FloatArray {
        val frames = MelSpectrogram.framesIn(samples.size).toLong()
        val mel = FloatBuffer.wrap(MelSpectrogram.compute(samples))
        val shape = longArrayOf(1, MelSpectrogram.BANDS.toLong(), frames)
        OnnxTensor.createTensor(env, mel, shape).use { signal ->
            OnnxTensor.createTensor(env, LongBuffer.wrap(longArrayOf(frames)), longArrayOf(1)).use { length ->
                speech.run(mapOf("audio_signal" to signal, "length" to length)).use { out ->
                    val result = (out[0] as OnnxTensor).floatBuffer
                    return FloatArray(result.remaining()).also(result::get)
                }
            }
        }
    }

    override fun close() {
        vad.close()
        speech.close()
    }

    companion object {
        const val CHUNK = 512
        private const val STATE = 128
    }
}
