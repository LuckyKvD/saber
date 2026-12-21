package com.adilhanney.saber

import android.content.Context
import org.json.JSONObject
import java.io.File

/**
 * Das laufende Gespräch für den Hauptprozess. Anrufbildschirm und Mini-Leiste laufen im Prozess ":call",
 * die Notiz wird in Feder (Hauptprozess) geschrieben. Die Datei enthält nur Nummer, Name und Startzeit,
 * liegt im App-Ordner ohne Sicherung und wird gelöscht, sobald das Gespräch endet.
 */
object ActiveCallFile {
    private const val NAME = "active_call.json"
    private const val MAX_AGE_MS = 12L * 60 * 60 * 1000
    private var lastKey: String? = null

    fun update(ctx: Context, number: String?, name: String?, start: Long) {
        val key = "${number ?: ""}|$start"
        if (key == lastKey && File(ctx.noBackupFilesDir, NAME).exists()) return
        try {
            val o = JSONObject()
                .put("number", number ?: "")
                .put("name", name ?: "")
                .put("start", start)
                .put("written", System.currentTimeMillis())
            File(ctx.noBackupFilesDir, NAME).writeText(o.toString())
            lastKey = key
        } catch (_: Throwable) {
        }
    }

    fun clear(ctx: Context) {
        lastKey = null
        try {
            File(ctx.noBackupFilesDir, NAME).delete()
        } catch (_: Throwable) {
        }
    }

    /** Nummer, Name und Startzeit des laufenden Gesprächs; null, wenn keines läuft oder die Datei zu alt ist. */
    fun read(ctx: Context): Map<String, Any>? {
        return try {
            val f = File(ctx.noBackupFilesDir, NAME)
            if (!f.exists()) return null
            val o = JSONObject(f.readText())
            if (System.currentTimeMillis() - o.optLong("written", 0L) > MAX_AGE_MS) return null
            mapOf(
                "number" to o.optString("number", ""),
                "name" to o.optString("name", ""),
                "start" to o.optLong("start", 0L),
            )
        } catch (_: Throwable) {
            null
        }
    }
}
