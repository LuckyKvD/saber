package com.adilhanney.saber

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.PorterDuffXfermode
import android.graphics.Shader
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import kotlin.math.abs

/**
 * „Feder-Stil“: runder Knopf mit schrägem Verlauf, darauf ein einfarbiges Zeichen mit langem Schatten,
 * alles in den Farben der gewählten Farbmischung. Jede App bekommt so dasselbe Aussehen: entweder aus ihrer
 * einfarbigen Ebene oder aus dem, was sich im Original vom Hintergrund abhebt.
 */
object FederStyle {
    const val ID = "feder"

    /** Stand der Zeichenweise; Teil des Zwischenspeicher-Schlüssels. */
    const val LOOK = 2

    /** Nachtblau und Gold, falls keine Farben mitkommen. */
    const val GROUND = 0xFF0B1A33.toInt()
    const val INK = 0xFFE3B84B.toInt()

    fun icon(res: Resources, original: Drawable, size: Int, ground: Int = GROUND, ink: Int = INK): Drawable {
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val half = size / 2f
        val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                size * 0.15f, size * 0.15f, size * 0.85f, size * 0.85f,
                mix(ground, Color.WHITE, 0.24f), mix(ground, Color.BLACK, 0.18f), Shader.TileMode.CLAMP,
            )
        }
        canvas.drawCircle(half, half, half, disc)

        val glyph = glyph(original, size)
        // Langer Schatten nach rechts unten, nur innerhalb des Knopfs.
        val layer = canvas.saveLayerAlpha(0f, 0f, size.toFloat(), size.toFloat(), 56)
        val shadow = Paint(Paint.FILTER_BITMAP_FLAG).apply { colorFilter = PorterDuffColorFilter(Color.BLACK, PorterDuff.Mode.SRC_IN) }
        var d = 1
        while (d <= size / 2) {
            canvas.drawBitmap(glyph, d.toFloat(), d.toFloat(), shadow)
            d += 1
        }
        val mask = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        Canvas(mask).drawCircle(half, half, half, Paint(Paint.ANTI_ALIAS_FLAG))
        canvas.drawBitmap(mask, 0f, 0f, Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) })
        canvas.restoreToCount(layer)

        canvas.drawBitmap(glyph, 0f, 0f, Paint(Paint.FILTER_BITMAP_FLAG).apply { colorFilter = PorterDuffColorFilter(ink, PorterDuff.Mode.SRC_IN) })
        glyph.recycle()
        mask.recycle()
        return BitmapDrawable(res, bitmap)
    }

    /** Das Zeichen als Deckungsmaske in Knopfgröße. */
    private fun glyph(original: Drawable, size: Int): Bitmap {
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val adaptive = if (Build.VERSION.SDK_INT >= 26) original as? AdaptiveIconDrawable else null
        val mono = if (Build.VERSION.SDK_INT >= 33) adaptive?.monochrome else null
        if (mono != null) {
            val m = mono.mutate()
            // Die Ebene ist 108 Einheiten groß, sichtbar sind die mittleren 72.
            val outer = size / 4
            m.setBounds(-outer, -outer, size + outer, size + outer)
            m.draw(canvas)
            return out
        }
        // Sonst: das Original rendern und alles herauslösen, was sich von der Hauptfarbe abhebt.
        val inner = size * 66 / 100
        val src = Bitmap.createBitmap(inner, inner, Bitmap.Config.ARGB_8888)
        val sc = Canvas(src)
        if (adaptive != null) {
            val outer = inner / 4
            for (part in listOfNotNull(adaptive.background, adaptive.foreground)) {
                part.setBounds(-outer, -outer, inner + outer, inner + outer)
                part.draw(sc)
            }
        } else {
            original.setBounds(0, 0, inner, inner)
            original.draw(sc)
        }
        val px = IntArray(inner * inner)
        src.getPixels(px, 0, inner, 0, 0, inner, inner)
        src.recycle()
        val result = extract(px)
        // Bei Vollflächen (adaptiver Hintergrund) die Ecken rund schneiden.
        val r = inner / 2f
        for (y in 0 until inner) {
            for (x in 0 until inner) {
                val dx = x + 0.5f - r
                val dy = y + 0.5f - r
                if (dx * dx + dy * dy > r * r) result[y * inner + x] = 0
            }
        }
        val start = (size - inner) / 2f
        val cut = Bitmap.createBitmap(result, inner, inner, Bitmap.Config.ARGB_8888)
        canvas.drawBitmap(cut, start, start, Paint(Paint.FILTER_BITMAP_FLAG))
        cut.recycle()
        return out
    }

    /** Deckung je Pixel: Abstand zur häufigsten Farbe; freigestellte Logos behalten ihre Form. */
    private fun extract(px: IntArray): IntArray {
        val counts = HashMap<Int, Int>()
        var opaque = 0
        for (p in px) {
            if (Color.alpha(p) < 128) continue
            opaque++
            val key = (Color.red(p) shr 5 shl 6) or (Color.green(p) shr 5 shl 3) or (Color.blue(p) shr 5)
            counts[key] = (counts[key] ?: 0) + 1
        }
        val shape = IntArray(px.size) { Color.alpha(px[it]) shl 24 }
        // Viel Durchsichtiges: das Logo selbst ist schon das Zeichen.
        if (opaque < px.size * 55 / 100) return shape
        val main = counts.maxByOrNull { it.value }?.key ?: return shape
        val br = (main shr 6) * 32 + 16
        val bg = ((main shr 3) and 7) * 32 + 16
        val bb = (main and 7) * 32 + 16
        val dist = IntArray(px.size) { i ->
            val p = px[i]
            if (Color.alpha(p) < 128) 0 else maxOf(abs(Color.red(p) - br), abs(Color.green(p) - bg), abs(Color.blue(p) - bb))
        }
        val top = dist.maxOrNull() ?: 0
        if (top < 48) return shape
        var covered = 0
        val out = IntArray(px.size) { i ->
            val a = ((dist[i] - 24) * 255 / maxOf(1, top * 6 / 10 - 24)).coerceIn(0, 255)
            if (a > 127) covered++
            a shl 24
        }
        return if (covered < px.size / 50) shape else out
    }

    private fun mix(a: Int, b: Int, t: Float): Int = Color.rgb(
        (Color.red(a) + (Color.red(b) - Color.red(a)) * t).toInt(),
        (Color.green(a) + (Color.green(b) - Color.green(a)) * t).toInt(),
        (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * t).toInt(),
    )
}
