package com.adilhanney.saber

import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject

/** Farben des Meldefensters, von Feder hinterlegt; bis dahin die Standardmischung. */
class PopupLook private constructor(val dark: Boolean, private val colors: JSONObject?) {
    private fun of(key: String, day: Long, night: Long): Int =
        (if (colors != null && colors.has(key)) colors.optLong(key) else if (dark) night else day).toInt()

    val window = of("window", 0xFFEAE3CE, 0xFF162C54)
    val card = of("card", 0xFFF6F1E4, 0xFF0E2040)
    val line = of("line", 0xFFC9C3B4, 0xFF3A4A68)
    val text = of("text", 0xFF0B1A33, 0xFFEDE6D3)
    val soft = of("soft", 0xFF45474F, 0xFFC5C6D0)
    val primary = of("primary", 0xFF14284B, 0xFFE3B84B)
    val onPrimary = of("onPrimary", 0xFFFFFFFF, 0xFF1A1405)
    val tertiary = of("tertiary", 0xFF715573, 0xFFDEBCDF)
    val tonal = of("tonal", 0xFFDBE2F9, 0xFF3F4759)
    val onTonal = of("onTonal", 0xFF141B2C, 0xFFDBE2F9)
    val error = of("error", 0xFFBA1A1A, 0xFFFFB4AB)

    companion object {
        fun read(ctx: Context, raw: String): PopupLook {
            val all = try { JSONObject(raw) } catch (_: Throwable) { null }
            val night = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
            val dark = when (all?.optString("mode")) {
                "light" -> false
                "dark" -> true
                else -> night
            }
            return PopupLook(dark, all?.optJSONObject(if (dark) "dark" else "light"))
        }
    }
}

/** Bausteine des Meldefensters, gestaltet wie das Sammelfenster in Feder (collected_popup.dart). */
class PopupViews(private val ctx: Context, val look: PopupLook) {
    fun dp(v: Int) = PhoneUi.dp(ctx, v)

    fun box(color: Int, radius: Int) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
    }

    private fun shade(color: Int, a: Int) = Color.argb(a, Color.red(color), Color.green(color), Color.blue(color))

    fun text(t: String, size: Float, color: Int, bold: Boolean = false, max: Int = 3) = TextView(ctx).apply {
        text = t
        textSize = size
        setTextColor(color)
        maxLines = max
        ellipsize = TextUtils.TruncateAt.END
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    private fun icon(res: Int, color: Int) = ImageView(ctx).apply {
        setImageResource(res)
        imageTintList = ColorStateList.valueOf(color)
    }

    /** Symbol in der Mitte einer farbigen Fläche. */
    private fun badge(res: Int, color: Int, ground: GradientDrawable, size: Int, iconSize: Int) = FrameLayout(ctx).apply {
        background = ground
        addView(icon(res, color), FrameLayout.LayoutParams(dp(iconSize), dp(iconSize), Gravity.CENTER))
        layoutParams = LinearLayout.LayoutParams(dp(size), dp(size))
    }

    /** Pillenknopf mit Symbol; ohne [ground] nur Schrift. */
    fun button(title: String, res: Int, ground: Int?, ink: Int, action: () -> Unit): View = LinearLayout(ctx).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        minimumHeight = dp(40)
        setPadding(dp(12), dp(6), dp(14), dp(6))
        background = RippleDrawable(ColorStateList.valueOf(shade(ink, 50)), ground?.let { box(it, 20) }, box(Color.WHITE, 20))
        addView(icon(res, ink), LinearLayout.LayoutParams(dp(18), dp(18)).apply { marginEnd = dp(6) })
        addView(text(title, 14f, ink, true, 1))
        contentDescription = title
        accessibilityDelegate = object : View.AccessibilityDelegate() {
            override fun onInitializeAccessibilityNodeInfo(host: View, info: android.view.accessibility.AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(host, info)
                info.className = "android.widget.Button"
            }
        }
        setOnClickListener { action() }
    }

    fun header(title: String): View = LinearLayout(ctx).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(4), 0, 0, dp(12))
        val ground = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(look.primary, look.tertiary)).apply { cornerRadius = dp(14).toFloat() }
        addView(badge(R.drawable.ic_popup_bell, look.onPrimary, ground, 40, 22))
        addView(text(title, 21f, look.text, false, 2), LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) })
    }

    /** Karte mit Farbstreifen je Art. [label] steht klein über dem Titel, [close] drückt sie weg. */
    fun card(kind: String, title: String, body: String, label: String?, close: (() -> Unit)?, buttons: List<View>): View {
        val color = when (kind) {
            "mail" -> Color.rgb(0x3B, 0x7D, 0xDD)
            "apps" -> Color.rgb(0x2E, 0x9E, 0x6B)
            else -> Color.rgb(0xD9, 0x82, 0x2B)
        }
        val symbol = when (kind) {
            "mail" -> R.drawable.ic_popup_mail
            "apps" -> R.drawable.ic_popup_chat
            else -> R.drawable.ic_popup_bell
        }
        val words = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            if (label != null) addView(text(label, 12f, color, true, 1))
            addView(text(title, 15f, look.text, true, 2))
            if (body.isNotBlank()) addView(text(body, 14f, look.soft, false, 3).apply { setPadding(0, dp(2), 0, 0) })
        }
        val top = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(badge(symbol, color, PhoneUi.oval(shade(color, 41)), 36, 20))
            addView(words, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(10) })
            if (close != null) {
                addView(
                    ImageView(ctx).apply {
                        setImageResource(R.drawable.ic_phone_close)
                        imageTintList = ColorStateList.valueOf(look.soft)
                        setPadding(dp(11), dp(11), dp(11), dp(11))
                        background = RippleDrawable(ColorStateList.valueOf(shade(look.text, 40)), null, PhoneUi.oval(Color.WHITE))
                        contentDescription = "Wegdrücken"
                        setOnClickListener { close() }
                    },
                    LinearLayout.LayoutParams(dp(40), dp(40)),
                )
            }
        }
        val inner = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(10), dp(6), dp(8))
            addView(top)
            if (buttons.isNotEmpty()) {
                addView(
                    PopupFlow(ctx, dp(6), dp(4), false).apply { for (b in buttons) addView(b) },
                    LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(6) },
                )
            }
        }
        return LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            background = box(look.card, 16)
            clipToOutline = true
            foreground = box(Color.TRANSPARENT, 16).apply { setStroke(dp(1), look.line) }
            addView(View(ctx).apply { setBackgroundColor(color) }, LinearLayout.LayoutParams(dp(4), ViewGroup.LayoutParams.MATCH_PARENT))
            addView(inner, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        }
    }
}

/** Reiht Knöpfe nebeneinander auf und bricht um, wenn der Platz nicht reicht. */
class PopupFlow(ctx: Context, private val gap: Int, private val runGap: Int, private val end: Boolean) : ViewGroup(ctx) {
    private fun rows(width: Int): List<List<View>> {
        val out = ArrayList<ArrayList<View>>()
        var x = 0
        for (i in 0 until childCount) {
            val c = getChildAt(i)
            if (out.isEmpty() || x + gap + c.measuredWidth > width) {
                out.add(arrayListOf(c))
                x = c.measuredWidth
            } else {
                out.last().add(c)
                x += gap + c.measuredWidth
            }
        }
        return out
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        for (i in 0 until childCount) {
            getChildAt(i).measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.AT_MOST), MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
        }
        val rows = rows(width)
        val height = rows.sumOf { r -> r.maxOf { it.measuredHeight } } + runGap * (rows.size - 1).coerceAtLeast(0)
        setMeasuredDimension(width, resolveSize(height, heightMeasureSpec))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        var y = 0
        for (row in rows(r - l)) {
            val high = row.maxOf { it.measuredHeight }
            var x = if (end) (r - l) - row.sumOf { it.measuredWidth } - gap * (row.size - 1) else 0
            for (c in row) {
                val top = y + (high - c.measuredHeight) / 2
                c.layout(x, top, x + c.measuredWidth, top + c.measuredHeight)
                x += c.measuredWidth + gap
            }
            y += high + runGap
        }
    }
}
