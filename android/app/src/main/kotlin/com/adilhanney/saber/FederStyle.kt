package com.adilhanney.saber

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.os.Build

/** „Feder-Stil“: runder Grund und einfarbige Symbol-Ebene in den Farben der gewählten Farbmischung, sonst das Original verkleinert. */
object FederStyle {
    const val ID = "feder"
    /** Nachtblau und Gold, falls keine Farben mitkommen. */
    const val GROUND = 0xFF0B1A33.toInt()
    const val INK = 0xFFE3B84B.toInt()

    fun icon(res: Resources, original: Drawable, size: Int, ground: Int = GROUND, ink: Int = INK): Drawable {
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawCircle(size / 2f, size / 2f, size / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ground })
        val mono = if (Build.VERSION.SDK_INT >= 33 && original is AdaptiveIconDrawable) original.monochrome else null
        if (mono != null) {
            val glyph = mono.mutate()
            glyph.colorFilter = PorterDuffColorFilter(ink, PorterDuff.Mode.SRC_IN)
            // Die Ebene ist 108 Einheiten groß, sichtbar sind die mittleren 72.
            val outer = size / 4
            glyph.setBounds(-outer, -outer, size + outer, size + outer)
            glyph.draw(canvas)
        } else {
            val inset = size * 17 / 100
            original.setBounds(inset, inset, size - inset, size - inset)
            original.draw(canvas)
        }
        return BitmapDrawable(res, bitmap)
    }
}
