package com.adilhanney.saber

import android.content.Context
import org.json.JSONArray
import java.io.File

/**
 * Fünf eigene SMS-Texte zum Ablehnen eines Anrufs. Liegen in einer kleinen Datei, weil der
 * Anrufbildschirm in einem eigenen Prozess läuft und SharedPreferences dort veralten.
 */
object RejectReplies {
    const val COUNT = 5
    private val DEFAULTS = listOf(
        "Ich rufe zurück.",
        "Ich bin gerade in einem Gespräch und melde mich.",
        "Ich kann gerade nicht. Bitte schreib mir.",
        "",
        "",
    )

    private fun file(ctx: Context) = File(ctx.filesDir, "phone_replies.json")

    fun load(ctx: Context): List<String> = try {
        val a = JSONArray(file(ctx).readText())
        List(COUNT) { a.optString(it, "") }
    } catch (_: Throwable) {
        DEFAULTS
    }

    fun save(ctx: Context, texts: List<String>): Boolean = try {
        val tmp = File(ctx.filesDir, "phone_replies.json.tmp")
        tmp.writeText(JSONArray(List(COUNT) { texts.getOrElse(it) { "" }.trim() }).toString())
        tmp.renameTo(file(ctx))
    } catch (_: Throwable) {
        false
    }
}
