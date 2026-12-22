package one.wafler.transportia

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Starts the app afresh, for after a backup is restored
 * (`lib/services/app_restart.dart` is the other end).
 *
 * Everything the app read from storage at launch is held in memory; a new
 * process reads the restored storage the way a launch does, migrations
 * first. The launcher's task is restarted before this process exits, so
 * Android brings the app straight back.
 */
class AppRestart private constructor(
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "transportia/app_restart"

        fun register(engine: FlutterEngine, activity: Activity) {
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler(AppRestart(activity))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "restart") {
            result.notImplemented()
            return
        }
        val component = activity.packageManager
            .getLaunchIntentForPackage(activity.packageName)
            ?.component
        if (component == null) {
            result.success(false)
            return
        }
        result.success(true)
        activity.startActivity(Intent.makeRestartActivityTask(component))
        Runtime.getRuntime().exit(0)
    }
}
