package com.adilhanney.saber

import android.app.Activity
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import com.google.mlkit.common.model.DownloadConditions
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Feder: Übersetzen auf dem Gerät (ML Kit). Der Text verlässt das Gerät nicht.
 * Nur das Sprachpaket (einmalig je Sprache) wird aus dem Internet geladen.
 * Die Ausgangssprache wird aus dem Text erkannt.
 */
class MlTranslateChannel(@Suppress("unused") private val activity: Activity) {
    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/mltranslate")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "translate" -> {
                        val texts = call.argument<List<String>>("texts") ?: emptyList()
                        val target = call.argument<String>("target") ?: "de"
                        translate(texts, target, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun translate(texts: List<String>, target: String, result: MethodChannel.Result) {
        val tgt = TranslateLanguage.fromLanguageTag(target)
        if (tgt == null) {
            result.error("lang", "Die Zielsprache kann das Gerät nicht übersetzen.", null)
            return
        }
        val sample = texts.joinToString(" ").take(1500)
        val identifier = LanguageIdentification.getClient()
        identifier.identifyLanguage(sample)
            .addOnSuccessListener { code ->
                identifier.close()
                val src = if (code == "und") null else TranslateLanguage.fromLanguageTag(code)
                if (src == null) {
                    result.error("lang", "Die Sprache des Textes wurde nicht erkannt oder wird nicht unterstützt.", null)
                } else if (src == tgt) {
                    result.success(texts)
                } else {
                    run(texts, src, tgt, result)
                }
            }
            .addOnFailureListener {
                identifier.close()
                result.error("id", "Spracherkennung fehlgeschlagen: ${it.message}", null)
            }
    }

    private fun run(texts: List<String>, src: String, tgt: String, result: MethodChannel.Result) {
        val translator = Translation.getClient(
            TranslatorOptions.Builder().setSourceLanguage(src).setTargetLanguage(tgt).build(),
        )
        translator.downloadModelIfNeeded(DownloadConditions.Builder().build())
            .addOnSuccessListener {
                val out = ArrayList<String>(texts)
                fun next(from: Int) {
                    var i = from
                    while (i < texts.size && texts[i].isBlank()) i++
                    if (i >= texts.size) {
                        translator.close()
                        result.success(out)
                        return
                    }
                    val at = i
                    translator.translate(texts[at])
                        .addOnSuccessListener {
                            out[at] = it
                            next(at + 1)
                        }
                        .addOnFailureListener {
                            translator.close()
                            result.error("tr", "Übersetzen fehlgeschlagen: ${it.message}", null)
                        }
                }
                next(0)
            }
            .addOnFailureListener {
                translator.close()
                result.error(
                    "model",
                    "Das Sprachpaket konnte nicht geladen werden (einmalig Internet nötig): ${it.message}",
                    null,
                )
            }
    }
}
