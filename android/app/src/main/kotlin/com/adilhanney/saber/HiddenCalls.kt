package com.adilhanney.saber

import android.content.Context
import android.telecom.Call
import java.io.File

/**
 * Anrufe ohne Rufnummer. Ist der Schalter aus, klingelt es nicht und es erscheint kein
 * Anrufbildschirm; abgewiesen wird der Anruf nicht. Marker-Datei, weil der Prozess ":call"
 * eigene SharedPreferences hätte.
 */
object HiddenCalls {
    private fun file(ctx: Context) = File(ctx.filesDir, "phone_hidden_quiet")

    fun accept(ctx: Context): Boolean = !file(ctx).exists()

    fun setAccept(ctx: Context, on: Boolean): Boolean = try {
        if (on) file(ctx).delete() else file(ctx).createNewFile()
        accept(ctx) == on
    } catch (_: Throwable) {
        false
    }

    /** Nach einem Notruf klingelt der Rückruf immer. */
    fun quiet(ctx: Context, details: Call.Details?): Boolean =
        details != null && details.handle?.schemeSpecificPart.isNullOrBlank() &&
            !details.hasProperty(Call.Details.PROPERTY_EMERGENCY_CALLBACK_MODE) && !accept(ctx)
}
