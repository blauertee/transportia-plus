package one.wafler.transportia

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Reads the app's own lines from logcat, for "Copy logs" in the advanced
 * settings (`lib/services/logcat_service.dart` is the other end).
 *
 * Since Android 4.1 an app may read logcat without a permission, and sees
 * only the lines its own user id wrote. That covers earlier runs of the app
 * too (a crash before a restart), as long as the device's small shared
 * buffer still holds them, so nothing is filtered by process.
 */
class LogcatReader private constructor() : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "transportia/logcat"

        fun register(engine: FlutterEngine) {
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler(LogcatReader())
        }
    }

    /** logcat can take a moment on a full buffer: kept off the UI thread. */
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> worker.execute {
                try {
                    // -d dumps and exits; threadtime puts the date and time
                    // first on each line, which the Dart side reads the span
                    // from.
                    val process = ProcessBuilder("logcat", "-d", "-v", "threadtime")
                        .redirectErrorStream(true)
                        .start()
                    val text = process.inputStream.bufferedReader().use { it.readText() }
                    process.waitFor()
                    main.post { result.success(text) }
                } catch (e: Exception) {
                    main.post { result.error("logcat", e.message, null) }
                }
            }
            else -> result.notImplemented()
        }
    }
}
