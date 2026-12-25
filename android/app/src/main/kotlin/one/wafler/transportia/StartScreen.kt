package one.wafler.transportia

import android.app.Activity
import android.os.Build
import android.view.View
import android.view.ViewGroup
import android.window.SplashScreenView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * What Android shows while the app loads
 * (`lib/services/start_screen_service.dart` is the other end).
 *
 * Android 12 and up draw it from a style in `res/values/start_screens.xml`,
 * in a process of their own and before any of the app runs. They keep the
 * style the app last asked for, so a new look shows from the next start on.
 * Older versions always show the default one.
 */
class StartScreen private constructor(
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "transportia/start_screen"

        /**
         * Rather too long: the app starts its slow work after it, and a hand
         * over that is still to come would have to wait for that.
         */
        private const val LONGEST_HAND_OVER_MS = 1500L

        fun register(engine: FlutterEngine, activity: Activity) {
            val startScreen = StartScreen(activity)
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler(startScreen)
            startScreen.cutToApp()
        }
    }

    private var isGone = false

    /** Tells the app that the rider sees it now. */
    private var onGone: MethodChannel.Result? = null

    /**
     * Left to itself, Android fades its start screen out over the app, which
     * takes a third of a second.
     *
     * Instead it hands over a copy, which it adds to our window, and hides its
     * own in the frame that first draws the copy. With the copy hidden from
     * the start, that frame goes straight from the start screen to the app.
     */
    private fun cutToApp() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val window = activity.window.decorView as ViewGroup
        window.setOnHierarchyChangeListener(object : ViewGroup.OnHierarchyChangeListener {
            override fun onChildViewAdded(parent: View, child: View) {
                if (child !is SplashScreenView) return
                child.visibility = View.INVISIBLE
                // A surface of its own, which does not follow its parent.
                child.iconView?.visibility = View.INVISIBLE
            }

            override fun onChildViewRemoved(parent: View, child: View) = Unit
        })
        activity.splashScreen.setOnExitAnimationListener { copy ->
            copy.remove()
            isGone = true
            sayGoneOnceDrawn()
        }
    }

    private fun onAppIsUp(result: MethodChannel.Result) {
        onGone = result
        // Before Android 12 it goes by itself, as soon as the window draws.
        if (isGone || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return sayGoneOnceDrawn()
        // About to be handed over. Or there was none, as when a link opens the
        // app on Android 12, which Android does not say.
        activity.window.decorView.postDelayed(::sayGone, LONGEST_HAND_OVER_MS)
    }

    /** Not before the window has drawn: what the app does next holds that up. */
    private fun sayGoneOnceDrawn() {
        val window = activity.window.decorView
        window.postOnAnimation { window.postOnAnimation(::sayGone) }
    }

    private fun sayGone() {
        onGone?.success(null)
        onGone = null
    }

    private fun setLook(look: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        // 0 for a look there is no style for, which is the default.
        val style = activity.resources.getIdentifier(
            "StartScreen_$look",
            "style",
            activity.packageName,
        )
        activity.splashScreen.setSplashScreenTheme(style)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "appIsUp" -> onAppIsUp(result)
            "setLook" -> {
                setLook(call.arguments as String)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
