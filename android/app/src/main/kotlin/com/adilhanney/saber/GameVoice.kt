package com.adilhanney.saber

import android.content.Context
import android.speech.tts.TextToSpeech
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Feder: Spiele sprechen kurze Ansagen über die Android-Sprachsynthese (keine eigenen Aufnahmen, kein Netz von Feder aus).
 * Ob eine Stimme offline klingt, entscheidet das Gerät. Ohne deutsche Stimme passiert nichts.
 */
class GameVoice(private val ctx: Context) {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var failed = false
    private val queue = ArrayList<Triple<String, Float, Float>>()

    private fun ensure() {
        if (tts != null || failed) return
        tts = TextToSpeech(ctx.applicationContext) { status ->
            val t = tts
            if (status != TextToSpeech.SUCCESS || t == null) {
                failed = true
                return@TextToSpeech
            }
            val r = t.setLanguage(Locale.GERMAN)
            if (r == TextToSpeech.LANG_MISSING_DATA || r == TextToSpeech.LANG_NOT_SUPPORTED) {
                failed = true
                return@TextToSpeech
            }
            ready = true
            val pending = ArrayList(queue)
            queue.clear()
            for ((text, pitch, rate) in pending) say(text, pitch, rate)
        }
    }

    private fun say(text: String, pitch: Float, rate: Float) {
        val t = tts ?: return
        t.setPitch(pitch)
        t.setSpeechRate(rate)
        t.speak(text, TextToSpeech.QUEUE_ADD, null, "feder-game-voice")
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/gamevoice").setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = (call.argument<String>("text") ?: "").take(300)
                    val pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat().coerceIn(0.5f, 2.0f)
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat().coerceIn(0.5f, 2.0f)
                    ensure()
                    if (failed) {
                        result.success(false)
                    } else {
                        if (ready) say(text, pitch, rate) else if (queue.size < 5) queue.add(Triple(text, pitch, rate))
                        result.success(true)
                    }
                }
                "stop" -> {
                    tts?.stop()
                    queue.clear()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun shutdown() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        ready = false
    }
}
