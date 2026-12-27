package com.adilhanney.saber

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.SystemClock
import android.view.View
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

/** Fallendes Konfetti für das Geburtstagsfenster; nimmt keine Berührungen an. */
class ConfettiView(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val colors = intArrayOf(0xFFFF6B6B.toInt(), 0xFFFFD43B.toInt(), 0xFF51CF66.toInt(), 0xFF4DABF7.toInt(), 0xFFCC5DE8.toInt(), 0xFFFF922B.toInt())
    private val start = SystemClock.uptimeMillis()

    override fun onDraw(canvas: Canvas) {
        val t = ((SystemClock.uptimeMillis() - start) % 6000L) / 6000f
        val r = Random(7)
        val d = resources.displayMetrics.density
        for (i in 0 until 220) {
            val x = r.nextFloat() * width
            val y = ((r.nextFloat() + t * (1 + r.nextInt(2))) % 1f) * (height + 40 * d) - 20 * d
            val turn = r.nextFloat() * 6.283f + t * 6.283f * (1 + r.nextInt(4))
            paint.color = colors[i % colors.size]
            canvas.save()
            canvas.translate(x + sin(turn) * 14 * d, y)
            canvas.rotate(Math.toDegrees(turn.toDouble()).toFloat())
            val h = 7 * d * (0.35f + 0.65f * abs(cos(turn * 2)))
            canvas.drawRect(-4 * d, -h, 4 * d, h, paint)
            canvas.restore()
        }
        postInvalidateOnAnimation()
    }
}
