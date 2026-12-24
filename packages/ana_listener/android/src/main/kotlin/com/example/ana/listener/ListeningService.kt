package com.example.ana.listener

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import kotlin.concurrent.thread
import kotlin.math.sqrt

/**
 * Listens for as long as it runs, including with the screen off.
 *
 * Nothing is recorded or sent anywhere: audio lives in memory until the
 * utterance it belongs to has been transcribed.
 */
class ListeningService : Service() {
    @Volatile private var running = false
    private var worker: Thread? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            emit(mapOf("type" to "stopped"))
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            showNotification()
        } catch (e: RuntimeException) {
            fail("Android didn't allow listening in the background", e)
            return START_NOT_STICKY
        }
        if (worker == null) {
            wakeLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ana:listening")
                .also { @SuppressLint("WakelockTimeout") it.acquire() }
            running = true
            worker = thread(name = "ana-listening") { listen() }
        }
        return START_NOT_STICKY
    }

    /** Swiping Ana away means the reading session is over. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    override fun onDestroy() {
        running = false
        worker = null
        wakeLock?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }

    private fun fail(message: String, cause: Throwable? = null) {
        Log.e(TAG, message, cause)
        emit(mapOf("type" to "error", "message" to message))
        stopSelf()
    }

    private fun listen() {
        android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_AUDIO)
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            return fail("Listening needs the microphone")
        }
        try {
            pump(model(applicationContext))
        } catch (e: Exception) {
            if (running) fail("Listening stopped unexpectedly", e)
        }
    }

    private fun pump(model: SpeechModel) {
        val segmenter = Segmenter()
        val interruptions = Interruptions()
        // The last utterance, with those it was joined to.
        var recent = emptyList<FloatArray>()
        val pcm = ShortArray(SpeechModel.CHUNK)
        var guarding = false
        var microphone = openMicrophone(cancelEcho = false)
            ?: return fail("The microphone isn't available")
        try {
            emit(mapOf("type" to "ready"))
            model.resetVad()
            while (running) {
                if (muted != guarding) {
                    guarding = !guarding
                    microphone.close()
                    microphone = openMicrophone(cancelEcho = guarding)
                        ?: return fail("The microphone was disconnected")
                    model.resetVad()
                    interruptions.reset()
                    if (!guarding) {
                        segmenter.resumeAtGap()
                        recent = emptyList()
                        keep = 0
                    }
                }
                if (!microphone.read(pcm)) return fail("The microphone was disconnected")
                val chunk = FloatArray(pcm.size) { pcm[it] / 32768f }
                val probability = model.speechProbability(chunk)
                if (guarding) {
                    // Ana must not answer herself, only notice being told to stop.
                    interruptions.add(chunk, probability)?.let { window ->
                        val started = SystemClock.uptimeMillis()
                        val logProbs = model.transcribe(window)
                        interruptions.checked(SystemClock.uptimeMillis() - started)
                        if (muted) emit(mapOf("type" to "overheard", "logProbs" to logProbs))
                    }
                    continue
                }
                var energy = 0f
                for (s in chunk) energy += s * s
                emit(mapOf("type" to "level", "value" to sqrt(energy / chunk.size).toDouble()))

                when (val event = segmenter.add(chunk, probability)) {
                    Segmenter.Event.Started -> emit(mapOf("type" to "started"))
                    is Segmenter.Event.Ended -> {
                        val samples = event.samples
                        var logProbs: FloatArray? = null
                        var joined: FloatArray? = null
                        if (samples != null) {
                            val earlier = recent.takeLast(keep)
                            recent = earlier + samples
                            // All of them, unless Ana says otherwise before the next one ends.
                            keep = recent.size
                            logProbs = model.transcribe(samples)
                            if (earlier.isNotEmpty() && recent.sumOf { it.size } <= LONGEST_JOINED) {
                                joined = model.transcribe(join(recent))
                            }
                        }
                        model.resetVad()
                        if (!muted) {
                            emit(mapOf("type" to "ended", "logProbs" to logProbs, "joined" to joined))
                        }
                    }
                    null -> {}
                }
            }
        } finally {
            microphone.close()
        }
    }

    /** Reopening can fail for a moment while the phone lets go of the old one. */
    private fun openMicrophone(cancelEcho: Boolean): Microphone? {
        repeat(5) {
            try {
                return Microphone(cancelEcho)
            } catch (e: RuntimeException) {
                Log.w(TAG, "Couldn't open the microphone", e)
                Thread.sleep(100)
            }
        }
        // Without echo cancelling Ana is harder to interrupt, but still works.
        return if (cancelEcho) openMicrophone(cancelEcho = false) else null
    }

    private fun join(parts: List<FloatArray>): FloatArray {
        val whole = FloatArray(parts.sumOf { it.size })
        var end = 0
        for (part in parts) {
            part.copyInto(whole, end)
            end += part.size
        }
        return whole
    }

    private fun showNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Listening", NotificationManager.IMPORTANCE_LOW),
        )
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        val stop = PendingIntent.getService(
            this, 0, Intent(this, ListeningService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ana_listener_icon)
            .setContentTitle(getString(R.string.ana_listener_title))
            .setContentText(getString(R.string.ana_listener_text))
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, getString(R.string.ana_listener_stop), stop).build())
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(1, notification)
        }
    }

    companion object {
        private const val TAG = "Ana"
        private const val CHANNEL = "listening"
        private const val ACTION_STOP = "stop"
        private const val LONGEST_JOINED = Microphone.RATE * 24

        /** Set while Ana speaks. */
        @Volatile var muted = false

        /** How many of the last utterances to transcribe again with the next one. */
        @Volatile var keep = 0

        /** Receives events on the main thread. */
        var listener: ((Map<String, Any?>) -> Unit)? = null

        private val main = Handler(Looper.getMainLooper())
        private fun emit(event: Map<String, Any?>) = main.post { listener?.invoke(event) }

        /** Loading takes a second or so, so the model outlives a pause. */
        private var loaded: SpeechModel? = null

        @Synchronized private fun model(context: Context) =
            loaded ?: SpeechModel(context).also { loaded = it }
    }
}
