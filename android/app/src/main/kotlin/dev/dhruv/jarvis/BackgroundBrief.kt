package dev.dhruv.jarvis

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Runs the same Dart code as Play now without the app on screen, so that it writes a new
 * script.json (lib/background.dart). Everything runs on the main thread.
 *
 * [done] is called once, with null when the script is ready or with what went wrong. It isn't
 * called after [cancel].
 */
class BackgroundBrief(private val context: Context, private val done: (String?) -> Unit) {

    private companion object {
        const val LIMIT_MS = 60_000L
        const val LIBRARY = "package:jarvis/background.dart"
        const val FUNCTION = "buildBriefInBackground"
    }

    private val handler = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var finished = false

    fun start() {
        handler.postDelayed({ finish("Getting the news took too long.") }, LIMIT_MS)
        try {
            // Without plugins: it needs none, and the microphone has no place here.
            val newEngine = FlutterEngine(context.applicationContext, null, false)
            engine = newEngine
            MethodChannel(newEngine.dartExecutor.binaryMessenger, "jarvis/core")
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "getFilesDir" -> result.success(context.filesDir.path)
                        "briefReady" -> {
                            result.success(null)
                            finish(null)
                        }
                        "briefFailed" -> {
                            result.success(null)
                            finish(call.arguments as? String ?: "The news couldn't be prepared.")
                        }
                        else -> if (!DayCalls.handle(context, call, result)) {
                            result.notImplemented()
                        }
                    }
                }
            newEngine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                    LIBRARY, FUNCTION
                )
            )
            Log.i(TAG, "Background Dart started")
        } catch (e: RuntimeException) {
            Log.e(TAG, "Background Dart didn't start", e)
            finish("The news couldn't be prepared in the background.")
        }
    }

    fun cancel() {
        finished = true
        handler.removeCallbacksAndMessages(null)
        val oldEngine = engine ?: return
        engine = null
        // Posted, because this can run inside a call that came from this engine.
        handler.post {
            oldEngine.destroy()
            Log.i(TAG, "Background Dart shut down")
        }
    }

    private fun finish(problem: String?) {
        if (finished) return
        cancel()
        done(problem)
    }
}
