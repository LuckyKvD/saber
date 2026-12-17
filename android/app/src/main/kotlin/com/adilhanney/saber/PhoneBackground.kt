package com.adilhanney.saber

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.File

/** Eigenes Hintergrundbild des Anrufbildschirms (legt die Flutter-Seite in den Dateien der App ab). */
object PhoneBackground {
    const val FILE = "phone_bg.jpg"

    /** Wie kräftig das Bild über dem dunklen Grund liegt (zart). */
    const val ALPHA = 0.30f

    fun load(ctx: Context): Bitmap? = try {
        val f = File(ctx.filesDir, FILE)
        if (!f.isFile) null
        else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(f.path, bounds)
            var sample = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= 1400) sample *= 2
            BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample })
        }
    } catch (_: Throwable) {
        null
    }
}
