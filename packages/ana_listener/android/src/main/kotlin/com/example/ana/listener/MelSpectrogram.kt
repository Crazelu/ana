package com.example.ana.listener

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** The log-mel features the speech model was trained on (NVIDIA NeMo's defaults). */
object MelSpectrogram {
    const val BANDS = 80
    private const val RATE = 16000
    private const val HOP = 160
    private const val WINDOW = 400
    private const val FFT = 512
    private const val BINS = FFT / 2 + 1

    private val window = FloatArray(FFT).also {
        val offset = (FFT - WINDOW) / 2
        for (i in 0 until WINDOW) {
            it[offset + i] = (0.5 - 0.5 * cos(2 * PI * i / (WINDOW - 1))).toFloat()
        }
    }

    private val filters: Array<FloatArray> = run {
        val top = toMel(RATE / 2.0)
        val edges = DoubleArray(BANDS + 2) { toHertz(top * it / (BANDS + 1)) }
        Array(BANDS) { band ->
            val (low, mid, high) = edges.slice(band..band + 2)
            FloatArray(BINS) { bin ->
                val f = bin * RATE / 2.0 / (BINS - 1)
                val height = max(0.0, min((f - low) / (mid - low), (high - f) / (high - mid)))
                (height * 2 / (high - low)).toFloat()
            }
        }
    }

    private fun toMel(hz: Double) =
        if (hz < 1000) hz * 3 / 200 else 15 + ln(hz / 1000) * 27 / ln(6.4)

    private fun toHertz(mel: Double) =
        if (mel < 15) mel * 200 / 3 else 1000 * exp((mel - 15) * ln(6.4) / 27)

    fun framesIn(samples: Int) = 1 + samples / HOP

    /** Returns [BANDS] rows of [framesIn] columns, flattened. */
    fun compute(samples: FloatArray): FloatArray {
        val frames = framesIn(samples.size)
        val out = FloatArray(BANDS * frames)
        val re = FloatArray(FFT)
        val im = FloatArray(FFT)
        val power = FloatArray(BINS)
        for (t in 0 until frames) {
            for (i in 0 until FFT) {
                val at = t * HOP + i - FFT / 2
                val sample = samples.getOrElse(at) { 0f }
                val before = if (at in 1..samples.lastIndex) samples[at - 1] else 0f
                re[i] = (sample - 0.97f * before) * window[i]
                im[i] = 0f
            }
            fft(re, im)
            for (k in 0 until BINS) power[k] = re[k] * re[k] + im[k] * im[k]
            for (band in 0 until BANDS) {
                val filter = filters[band]
                var sum = 0f
                for (k in 0 until BINS) sum += filter[k] * power[k]
                out[band * frames + t] = ln(sum + 5.9604645e-8f)
            }
        }
        for (band in 0 until BANDS) normalize(out, band * frames, frames)
        return out
    }

    private fun normalize(values: FloatArray, from: Int, count: Int) {
        var mean = 0.0
        for (i in from until from + count) mean += values[i]
        mean /= count
        var variance = 0.0
        for (i in from until from + count) variance += (values[i] - mean) * (values[i] - mean)
        val deviation = sqrt(variance / max(1, count - 1)) + 1e-5
        for (i in from until from + count) {
            values[i] = ((values[i] - mean) / deviation).toFloat()
        }
    }

    private val cosines = FloatArray(FFT / 2) { cos(2 * PI * it / FFT).toFloat() }
    private val sines = FloatArray(FFT / 2) { sin(2 * PI * it / FFT).toFloat() }

    /** In-place radix-2 FFT. */
    private fun fft(re: FloatArray, im: FloatArray) {
        var j = 0
        for (i in 1 until FFT) {
            var bit = FFT shr 1
            while (j and bit != 0) {
                j = j xor bit
                bit = bit shr 1
            }
            j = j xor bit
            if (i < j) {
                re[i] = re[j].also { re[j] = re[i] }
                im[i] = im[j].also { im[j] = im[i] }
            }
        }
        var size = 2
        while (size <= FFT) {
            val half = size / 2
            val step = FFT / size
            for (start in 0 until FFT step size) {
                for (k in 0 until half) {
                    val c = cosines[k * step]
                    val s = -sines[k * step]
                    val a = start + k
                    val b = a + half
                    val x = re[b] * c - im[b] * s
                    val y = re[b] * s + im[b] * c
                    re[b] = re[a] - x
                    im[b] = im[a] - y
                    re[a] += x
                    im[a] += y
                }
            }
            size *= 2
        }
    }
}
