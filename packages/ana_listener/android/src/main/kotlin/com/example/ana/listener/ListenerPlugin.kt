package com.example.ana.listener

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

/** Answers on the same channels as ListenerPlugin.swift does on iOS and macOS. */
class ListenerPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private var activity: ActivityPluginBinding? = null
    private var microphoneAnswer: MethodChannel.Result? = null
    private var listener: ((Map<String, Any?>) -> Unit)? = null

    private val service get() = Intent(context, ListeningService::class.java)

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "ana/listener")
        methods.setMethodCallHandler(this)
        events = EventChannel(binding.binaryMessenger, "ana/listener/events")
        events.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        // With no engine there is nobody to answer, so don't keep the mic open.
        // Another engine, such as one for background work, may come and go.
        if (listener != null && ListeningService.listener === listener) {
            ListeningService.listener = null
            context.stopService(service)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        listener = { events.success(it) }
        ListeningService.listener = listener
    }

    override fun onCancel(arguments: Any?) {
        if (ListeningService.listener === listener) ListeningService.listener = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> try {
                context.startForegroundService(service)
                result.success(null)
            } catch (e: RuntimeException) {
                result.error("start", "Android didn't allow listening to start", e.message)
            }
            "stop" -> {
                context.stopService(service)
                result.success(null)
            }
            "mute" -> {
                ListeningService.muted = call.arguments as Boolean
                result.success(null)
            }
            "keep" -> {
                ListeningService.keep = call.arguments as Int
                result.success(null)
            }
            "hasMicrophone" -> result.success(hasMicrophone())
            "requestMicrophone" -> requestMicrophone(result)
            "openSettings" -> {
                open(
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", context.packageName, null),
                    ),
                )
                result.success(null)
            }
            "openVoiceSettings" -> {
                try {
                    open(Intent("com.android.settings.TTS_SETTINGS"))
                } catch (_: ActivityNotFoundException) {
                    open(Intent(Settings.ACTION_SETTINGS))
                }
                result.success(null)
            }
            "install" -> install(call.arguments as String, result)
            else -> result.notImplemented()
        }
    }

    private fun open(page: Intent) {
        val from: Activity? = activity?.activity
        if (from != null) from.startActivity(page)
        else context.startActivity(page.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    private fun hasMicrophone() =
        context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    /** Answers whether the microphone may be used, asking the person first if need be. */
    private fun requestMicrophone(result: MethodChannel.Result) {
        val asker = activity?.activity
        if (asker == null || hasMicrophone()) return result.success(hasMicrophone())
        microphoneAnswer?.success(false)
        microphoneAnswer = result
        val wanted = mutableListOf(Manifest.permission.RECORD_AUDIO)
        // Only for showing the notification while listening; optional.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            wanted += Manifest.permission.POST_NOTIFICATIONS
        }
        asker.requestPermissions(wanted.toTypedArray(), MICROPHONE_REQUEST)
    }

    override fun onRequestPermissionsResult(
        code: Int, permissions: Array<out String>, results: IntArray,
    ): Boolean {
        if (code != MICROPHONE_REQUEST) return false
        microphoneAnswer?.success(hasMicrophone())
        microphoneAnswer = null
        return true
    }

    /**
     * Copies a Flutter asset to a file and returns its path. SQLite can't read
     * from inside the APK. Repeated only when the app has been updated.
     */
    private fun install(asset: String, result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        thread(name = "ana-install") {
            try {
                val updated = context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime
                val folder = File(context.noBackupFilesDir, "assets")
                val target = File(folder, "$updated-${File(asset).name}")
                if (!target.exists()) {
                    folder.deleteRecursively()
                    folder.mkdirs()
                    val partial = File(folder, "partial")
                    context.assets.open("flutter_assets/$asset").use { from ->
                        partial.outputStream().use(from::copyTo)
                    }
                    if (!partial.renameTo(target)) throw IOException("Couldn't move $partial")
                }
                main.post { result.success(target.path) }
            } catch (e: IOException) {
                main.post { result.error("install", "Couldn't unpack $asset", e.message) }
            }
        }
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activity?.removeRequestPermissionsResultListener(this)
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    private companion object {
        /** Unlikely to be another plugin's. */
        const val MICROPHONE_REQUEST = 0x416E
    }
}
