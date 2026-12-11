package dev.quoit.sdk

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import android.os.Handler
import android.os.Looper
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Quoit native layer (ADR-0006). Registration does no work: nothing runs until Dart calls a
 * method or subscribes to shakes, which the SDK only does after the first frame. Every handler
 * catches everything, because a native exception here must never crash the host app.
 */
class QuoitPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private var context: Context? = null
    private var methods: MethodChannel? = null
    private var shakes: EventChannel? = null
    private var sensorListener: SensorEventListener? = null

    // Package-manager and disk calls run here, never on the main thread: host apps using
    // StrictMode with penaltyDeath in debug builds would otherwise crash.
    private var worker: ExecutorService? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "dev.quoit/platform").also {
            it.setMethodCallHandler(this)
        }
        shakes = EventChannel(binding.binaryMessenger, "dev.quoit/shake").also {
            it.setStreamHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopSensor()
        worker?.shutdown()
        worker = null
        methods?.setMethodCallHandler(null)
        shakes?.setStreamHandler(null)
        methods = null
        shakes = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context ?: return result.error("unavailable", "not attached", null)
        if (call.method == "openUrl") {
            // On the main thread, which starting an activity needs; never throws.
            val url = (call.arguments as? Map<*, *>)?.get("url") as? String
            return result.success(openUrl(ctx, url))
        }
        val work: (() -> Any?)? = when (call.method) {
            "appInfo" -> { -> appInfo(ctx) }
            "deviceInfo" -> { ->
                mapOf(
                    "model" to "${Build.MANUFACTURER} ${Build.MODEL}".trim(),
                    "osVersion" to "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
                )
            }
            "installerId" -> { -> installerId(ctx) }
            "supportDirectory" -> { -> supportDirectory(ctx) }
            else -> null
        }
        if (work == null) return result.notImplemented()
        val executor = worker ?: Executors.newSingleThreadExecutor().also { worker = it }
        try {
            executor.execute {
                val outcome = try {
                    Result.success(work())
                } catch (t: Throwable) {
                    Result.failure(t)
                }
                main.post {
                    outcome.fold(
                        onSuccess = { result.success(it) },
                        // Error type only: messages can carry device or app data.
                        onFailure = { result.error("native_error", it.javaClass.simpleName, null) },
                    )
                }
            }
        } catch (t: Throwable) {
            result.error("native_error", t.javaClass.simpleName, null)
        }
    }

    private fun appInfo(ctx: Context): Map<String, String> {
        val info = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
        val build = if (Build.VERSION.SDK_INT >= 28) {
            info.longVersionCode.toString()
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toString()
        }
        return mapOf(
            "appId" to ctx.packageName,
            "version" to (info.versionName ?: "0"),
            "buildNumber" to build,
        )
    }

    /** Opens an https link in whatever handles it (browser, store, distribution app). */
    private fun openUrl(ctx: Context, url: String?): Boolean {
        if (!UrlPolicy.isOpenable(url)) return false
        return try {
            // Browsable only: never an exported activity that is not meant for web links.
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            // Never into the host app itself (its own App Links): a server-chosen link must
            // not trigger the app's deep links.
            if (intent.resolveActivity(ctx.packageManager)?.packageName == ctx.packageName) {
                return false
            }
            ctx.startActivity(intent)
            true
        } catch (_: Throwable) {
            false // no app handles it, or the system refused
        }
    }

    /** Raw installer package (e.g. com.android.vending); Dart maps it to an install source. */
    private fun installerId(ctx: Context): String? {
        val pm: PackageManager = ctx.packageManager
        return if (Build.VERSION.SDK_INT >= 30) {
            pm.getInstallSourceInfo(ctx.packageName).installingPackageName
        } else {
            @Suppress("DEPRECATION")
            pm.getInstallerPackageName(ctx.packageName)
        }
    }

    /** Excluded from Auto Backup: pending reports must never leave the device except by upload. */
    private fun supportDirectory(ctx: Context): String {
        // Keeps the codename: queued reports and the install id already live there (ADR-0018 phase C).
        val dir = File(ctx.noBackupFilesDir, "bugloop")
        if (!dir.exists()) dir.mkdirs()
        return dir.absolutePath
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        // A second listen without a cancel (hot restart, a lost cancel) must not leave the first
        // accelerometer listener running for the rest of the process.
        stopSensor()
        val ctx = context ?: return
        val sink = events ?: return
        try {
            val manager = ctx.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
            val sensor = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
            val args = arguments as? Map<*, *>
            val threshold = (args?.get("thresholdG") as? Number)?.toDouble()?.coerceIn(1.5, 6.0) ?: 2.7
            val peaks = (args?.get("requiredPeaks") as? Number)?.toInt()?.coerceIn(1, 6) ?: 2
            val detector = ShakeDetector(thresholdG = threshold, requiredPeaks = peaks)
            val listener = object : SensorEventListener {
                override fun onSensorChanged(event: SensorEvent) {
                    val v = event.values
                    if (detector.onSample(v[0], v[1], v[2], event.timestamp / 1_000_000)) {
                        sink.success(null)
                    }
                }

                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
            }
            manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
            sensorListener = listener
        } catch (t: Throwable) {
            sink.error("native_error", t.javaClass.simpleName, null)
        }
    }

    override fun onCancel(arguments: Any?) = stopSensor()

    private fun stopSensor() {
        val listener = sensorListener ?: return
        try {
            (context?.getSystemService(Context.SENSOR_SERVICE) as? SensorManager)?.unregisterListener(listener)
        } catch (_: Throwable) {
            // Best effort on teardown.
        }
        sensorListener = null
    }
}
