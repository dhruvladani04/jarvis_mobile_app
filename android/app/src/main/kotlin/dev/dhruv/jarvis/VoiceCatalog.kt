package dev.dhruv.jarvis

import android.content.Context
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice

/**
 * Lists the phone's voices and lets the screen try them out. Briefs and alarms are spoken by
 * [JarvisSessionService], not here. Everything runs on the main thread.
 */
class VoiceCatalog(private val context: Context) {

    companion object {
        private const val SAMPLE = "Good morning, Dhruv. JARVIS at your service."
        private const val INIT_LIMIT_MS = 20_000L

        fun isBritish(voice: Voice) = voice.locale.country in setOf("GB", "GBR")

        /** English, downloaded, and working without internet. */
        fun isUsable(voice: Voice) = voice.locale.language in setOf("en", "eng") &&
            !voice.isNetworkConnectionRequired &&
            TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in voice.features.orEmpty()

        fun find(engine: TextToSpeech, name: String): Voice? =
            engine.voices.orEmpty().firstOrNull { it.name == name && isUsable(it) }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var onReady: ((Boolean) -> Unit)? = null
    private var onTried: ((String?) -> Unit)? = null
    private var tryNumber = 0

    /** Gives the usable voices, British ones first, or null if the speech engine doesn't start. */
    fun list(done: (List<Voice>?) -> Unit) = open { ready ->
        done(
            if (!ready) null
            else tts?.voices.orEmpty().filter(::isUsable).sortedWith(
                compareBy({ !isBritish(it) }, { it.locale.displayCountry }, { it.name })
            )
        )
    }

    /** Says the sample sentence. Gives null when it's over, or what went wrong. */
    fun tryOut(name: String, done: (String?) -> Unit) {
        stop()
        val engine = tts ?: return done("The voices aren't loaded yet.")
        val voice = find(engine, name)
        if (voice == null || engine.setVoice(voice) != TextToSpeech.SUCCESS) {
            return done("This voice isn't available any more.")
        }
        onTried = done
        if (engine.speak(SAMPLE, TextToSpeech.QUEUE_FLUSH, null, "$tryNumber") !=
            TextToSpeech.SUCCESS
        ) {
            finishTry("The speech engine refused to speak.")
        }
    }

    fun stop() {
        tts?.stop()
        finishTry(null)
    }

    fun close() {
        stop()
        handler.removeCallbacksAndMessages(null)
        finishOpen(false)
        tts?.shutdown()
        tts = null
    }

    /** Starts fresh each time, because the engine or its voices may have changed in Settings. */
    private fun open(ready: (Boolean) -> Unit) {
        close()
        onReady = ready
        handler.postDelayed({ finishOpen(false) }, INIT_LIMIT_MS)
        // Posted, because Android can call back before the constructor has returned.
        lateinit var engine: TextToSpeech
        engine = TextToSpeech(context.applicationContext) { status ->
            handler.post { if (tts === engine) onInit(engine, status) }
        }
        tts = engine
    }

    private fun onInit(engine: TextToSpeech, status: Int) {
        handler.removeCallbacksAndMessages(null)
        engine.setAudioAttributes(alarmAudio(AudioAttributes.CONTENT_TYPE_SPEECH))
        engine.setOnUtteranceProgressListener(listener)
        finishOpen(status == TextToSpeech.SUCCESS)
    }

    private fun finishOpen(ready: Boolean) {
        val callback = onReady
        onReady = null
        callback?.invoke(ready)
    }

    private fun finishTry(error: String?) {
        tryNumber++ // Late callbacks from this try are ignored.
        val callback = onTried
        onTried = null
        callback?.invoke(error)
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String) {}
        override fun onDone(utteranceId: String) = finish(utteranceId, null)

        @Deprecated("Replaced by onError(String, Int), but still abstract")
        override fun onError(utteranceId: String) = onError(utteranceId, TextToSpeech.ERROR)

        override fun onError(utteranceId: String, errorCode: Int) =
            finish(utteranceId, "This voice couldn't speak (code $errorCode).")

        private fun finish(utteranceId: String, error: String?) {
            handler.post { if (utteranceId == "$tryNumber") finishTry(error) }
        }
    }
}
