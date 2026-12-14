package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Feder: Sprache in Text umwandeln (Android SpeechRecognizer). Es wird bevorzugt die
 * Erkennung auf dem Gerät genutzt; ob ein Sprachpaket dafür installiert ist, entscheidet Android.
 * Ohne Offline-Paket kann der Systemdienst die Aufnahme zur Erkennung an seinen Anbieter senden.
 * Feder selbst speichert nur den erkannten Text.
 */
class SpeechChannel(private val activity: Activity) {
    private var recognizer: SpeechRecognizer? = null
    private var pending: MethodChannel.Result? = null
    private lateinit var channel: MethodChannel

    private fun hasPermission() =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun finish(text: String?, error: String? = null) {
        val r = pending ?: return
        pending = null
        try { recognizer?.destroy() } catch (_: Exception) {}
        recognizer = null
        if (error != null) r.error("speech", error, null) else r.success(text ?: "")
    }

    private fun errorText(code: Int) = when (code) {
        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Nichts verstanden."
        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Keine Verbindung zum Spracherkennungsdienst."
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Keine Berechtigung für das Mikrofon."
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Die Spracherkennung ist gerade belegt."
        else -> "Spracherkennung fehlgeschlagen (Code $code)."
    }

    fun register(engine: FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/speech")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(SpeechRecognizer.isRecognitionAvailable(activity))
                "listen" -> {
                    if (!hasPermission()) {
                        result.error("denied", "Keine Berechtigung für das Mikrofon", null)
                    } else if (pending != null) {
                        result.error("busy", "Es läuft bereits eine Spracherkennung", null)
                    } else if (!SpeechRecognizer.isRecognitionAvailable(activity)) {
                        result.error("unavailable", "Auf diesem Gerät gibt es keine Spracherkennung.", null)
                    } else {
                        val lang = call.argument<String>("lang") ?: "de-DE"
                        pending = result
                        val rec = SpeechRecognizer.createSpeechRecognizer(activity)
                        recognizer = rec
                        rec.setRecognitionListener(object : RecognitionListener {
                            override fun onReadyForSpeech(params: Bundle?) {}
                            override fun onBeginningOfSpeech() {}
                            override fun onRmsChanged(rmsdB: Float) {}
                            override fun onBufferReceived(buffer: ByteArray?) {}
                            override fun onEndOfSpeech() {}
                            override fun onEvent(eventType: Int, params: Bundle?) {}
                            override fun onError(error: Int) = finish(null, errorText(error))
                            override fun onResults(results: Bundle?) {
                                val list = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                                finish(list?.firstOrNull() ?: "")
                            }
                            override fun onPartialResults(partialResults: Bundle?) {
                                val list = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                                val t = list?.firstOrNull()
                                if (t != null) channel.invokeMethod("partial", t)
                            }
                        })
                        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
                            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            // Ab Android 13: Satzzeichen und Großschreibung durch die Erkennung (wo vom Anbieter unterstützt).
                            putExtra("android.speech.extra.ENABLE_FORMATTING", "quality")
                            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500L)
                        }
                        rec.startListening(intent)
                    }
                }
                "stop" -> {
                    try { recognizer?.stopListening() } catch (_: Exception) {}
                    result.success(null)
                }
                "cancel" -> {
                    try { recognizer?.cancel() } catch (_: Exception) {}
                    finish(null, "Abgebrochen.")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
