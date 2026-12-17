package com.adilhanney.saber

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs

/** Gemeinsame Bausteine für Anrufbildschirm und Mini-Leiste (kein Flutter, nur Android-Ansichten). */
object PhoneUi {
    val background = Color.rgb(15, 20, 25)
    val grey = Color.rgb(52, 60, 68)
    val blue = Color.rgb(46, 125, 235)
    val green = Color.rgb(36, 160, 75)
    val red = Color.rgb(216, 52, 52)
    val textSoft = Color.rgb(165, 175, 185)

    fun dp(ctx: Context, v: Int) = (v * ctx.resources.displayMetrics.density).toInt()

    fun oval(color: Int) = GradientDrawable().apply {
        shape = GradientDrawable.OVAL
        setColor(color)
    }

    /** Runder Knopf mit weißem Symbol. Die Farbe lässt sich später über [recolor] ändern. */
    fun iconCircle(ctx: Context, res: Int, color: Int, sizeDp: Int, iconDp: Int): FrameLayout = FrameLayout(ctx).apply {
        background = oval(color)
        layoutParams = LinearLayout.LayoutParams(dp(ctx, sizeDp), dp(ctx, sizeDp))
        addView(
            ImageView(ctx).apply {
                setImageResource(res)
                layoutParams = FrameLayout.LayoutParams(dp(ctx, iconDp), dp(ctx, iconDp), Gravity.CENTER)
            },
        )
    }

    fun recolor(circle: FrameLayout, color: Int) {
        (circle.background as? GradientDrawable)?.setColor(color)
    }

    fun setIcon(circle: FrameLayout, res: Int) {
        (circle.getChildAt(0) as? ImageView)?.setImageResource(res)
    }

    /** Kreis mit Anfangsbuchstaben des Namens; bei Nummern und Notruf ein Personen-Symbol. */
    fun avatar(ctx: Context, name: String, sizeDp: Int, photo: android.graphics.Bitmap? = null): FrameLayout {
        val hue = (abs(name.hashCode()) % 360).toFloat()
        val color = Color.HSVToColor(floatArrayOf(hue, 0.45f, 0.55f))
        val first = name.trim().firstOrNull()
        return FrameLayout(ctx).apply {
            background = oval(color)
            layoutParams = LinearLayout.LayoutParams(dp(ctx, sizeDp), dp(ctx, sizeDp))
            if (photo != null) {
                outlineProvider = object : android.view.ViewOutlineProvider() {
                    override fun getOutline(view: View, outline: android.graphics.Outline) {
                        outline.setOval(0, 0, view.width, view.height)
                    }
                }
                clipToOutline = true
                addView(
                    ImageView(ctx).apply {
                        setImageBitmap(photo)
                        scaleType = ImageView.ScaleType.CENTER_CROP
                        layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                    },
                )
            } else if (first != null && first.isLetter()) {
                addView(
                    TextView(ctx).apply {
                        text = first.uppercaseChar().toString()
                        setTextColor(Color.WHITE)
                        textSize = sizeDp * 0.4f
                        gravity = Gravity.CENTER
                        layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                    },
                )
            } else {
                addView(
                    ImageView(ctx).apply {
                        setImageResource(R.drawable.ic_phone_person)
                        layoutParams = FrameLayout.LayoutParams(dp(ctx, sizeDp / 2), dp(ctx, sizeDp / 2), Gravity.CENTER)
                    },
                )
            }
        }
    }
}
