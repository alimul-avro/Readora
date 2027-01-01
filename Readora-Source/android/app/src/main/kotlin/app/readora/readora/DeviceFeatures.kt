package app.readora.readora

import android.app.Activity
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/** Reads text aloud with the voice of the phone. All calls come from the main thread. */
internal class Speaker(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private var engine: TextToSpeech? = null
    private var ready = false
    private var waiting: (() -> Unit)? = null
    private var pending: MethodChannel.Result? = null
    private var current = 0

    /** Answers with true once everything was read, and with false when it was stopped. */
    fun speak(text: String, rate: Float, language: String?, result: MethodChannel.Result) {
        finish(false)
        pending = result
        val id = (++current).toString()
        val start = { start(id, text, rate, language) }
        if (ready) {
            start()
            return
        }
        waiting = start
        if (engine != null) return
        engine = TextToSpeech(context.applicationContext) { status ->
            main.post {
                if (status == TextToSpeech.SUCCESS) {
                    ready = true
                    engine?.setOnUtteranceProgressListener(listener)
                    waiting?.invoke()
                } else {
                    engine?.shutdown()
                    engine = null
                    fail("This phone has no voice to read with.")
                }
                waiting = null
            }
        }
    }

    private fun start(id: String, text: String, rate: Float, language: String?) {
        val voice = engine ?: return
        val locale = if (language == null) Locale.getDefault() else Locale.forLanguageTag(language)
        if (voice.isLanguageAvailable(locale) >= TextToSpeech.LANG_AVAILABLE) {
            voice.language = locale
        } else if (language != null) {
            fail("This phone has no voice for this language. One can be added in its text-to-speech settings.")
            return
        }
        voice.setSpeechRate(rate)
        if (voice.speak(text, TextToSpeech.QUEUE_FLUSH, null, id) != TextToSpeech.SUCCESS) {
            fail("This phone could not read the text aloud.")
        }
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(id: String?) = Unit

        override fun onDone(id: String?) {
            main.post { if (id == current.toString()) finish(true) }
        }

        @Deprecated("Needed by Android, which calls the one with the code.")
        override fun onError(id: String?) {
            main.post {
                if (id == current.toString()) fail("This phone could not read the text aloud.")
            }
        }

        override fun onError(id: String?, code: Int) {
            main.post {
                if (id == current.toString()) fail("This phone could not read the text aloud.")
            }
        }
    }

    fun stop() {
        waiting = null
        engine?.stop()
        finish(false)
    }

    fun close() {
        stop()
        engine?.shutdown()
        engine = null
        ready = false
    }

    private fun finish(done: Boolean) {
        val result = pending
        pending = null
        result?.success(done)
    }

    private fun fail(message: String) {
        val result = pending
        pending = null
        result?.error("speech", message, null)
    }
}

/** The fingerprint or face that the phone knows, for the lock of the app. */
internal object Fingerprint {
    @Suppress("DEPRECATION")
    fun available(context: Context): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            context.getSystemService(BiometricManager::class.java)?.canAuthenticate() ==
            BiometricManager.BIOMETRIC_SUCCESS

    fun ask(activity: Activity, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(false)
            return
        }
        var open = true
        fun answer(known: Boolean) {
            if (!open) return
            open = false
            result.success(known)
        }
        BiometricPrompt.Builder(activity)
            .setTitle("Unlock Readora")
            .setNegativeButton("Use PIN", activity.mainExecutor) { _, _ -> answer(false) }
            .build()
            .authenticate(
                CancellationSignal(),
                activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(known: BiometricPrompt.AuthenticationResult?) {
                        answer(true)
                    }

                    override fun onAuthenticationError(code: Int, message: CharSequence?) {
                        answer(false)
                    }
                },
            )
    }
}
