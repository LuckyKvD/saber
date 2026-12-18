package com.adilhanney.saber

import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * Nachrichtenfenster in der Mitte über allen Apps: wer angerufen hat und wann, mit Anrufen und Löschen je Eintrag,
 * dazu „Verschieben“ (drei Stunden) und „Schließen“ (nächste Erinnerung wie geplant). Kein Fenster bei „Nicht stören“
 * oder ohne die Freigabe „Über anderen Apps einblenden“; dann bleibt die Meldung in der Leiste.
 */
object MissedCallAlert {
    private val handler = Handler(Looper.getMainLooper())
    private var view: View? = null
    private var wm: WindowManager? = null
    private val autoClose = Runnable { dismiss() }

    fun dismiss() {
        handler.removeCallbacks(autoClose)
        val v = view ?: return
        view = null
        try {
            wm?.removeView(v)
        } catch (_: Throwable) {
        }
    }

    /** Neu zeichnen, wenn das Fenster offen ist (nach Löschen oder Rückruf). */
    fun refresh(ctx: Context) {
        if (view != null) show(ctx)
    }

    private fun button(ctx: Context, text: String, color: Int, onClick: () -> Unit) = Button(ctx).apply {
        this.text = text
        isAllCaps = false
        setTextColor(Color.WHITE)
        background = GradientDrawable().apply {
            setColor(color)
            cornerRadius = PhoneUi.dp(ctx, 12).toFloat()
        }
        setOnClickListener { onClick() }
    }

    fun show(ctx: Context) {
        val list = MissedCalls.entries(ctx)
        if (list.isEmpty()) {
            dismiss()
            return
        }
        if (MissedCalls.doNotDisturbOn(ctx) || !Settings.canDrawOverlays(ctx)) return
        dismiss()
        val now = System.currentTimeMillis()
        val p = PhoneUi.dp(ctx, 18)
        val col = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        col.addView(
            TextView(ctx).apply {
                text = if (list.size == 1) "Verpasster Anruf" else "${list.size} verpasste Anrufe"
                textSize = 20f
                setTextColor(Color.WHITE)
                setTypeface(typeface, android.graphics.Typeface.BOLD)
            },
        )
        for (e in list.takeLast(5).reversed()) {
            val row = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(0, PhoneUi.dp(ctx, 14), 0, 0)
            }
            row.addView(TextView(ctx).apply { text = MissedCalls.name(ctx, e); textSize = 18f; setTextColor(Color.WHITE) })
            row.addView(TextView(ctx).apply { text = MissedCalls.ago(now, e.time); textSize = 14f; setTextColor(PhoneUi.textSoft) })
            val buttons = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL; setPadding(0, PhoneUi.dp(ctx, 6), 0, 0) }
            val lp = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).also { it.marginEnd = PhoneUi.dp(ctx, 8) }
            if (e.number.isNotBlank()) {
                buttons.addView(button(ctx, "Anrufen", PhoneUi.green) { MissedCalls.call(ctx, e.number) }, lp)
            }
            buttons.addView(button(ctx, "Löschen", PhoneUi.grey) { MissedCalls.delete(ctx, e.time) }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            row.addView(buttons)
            col.addView(row)
        }
        if (list.size > 5) {
            col.addView(TextView(ctx).apply { text = "… und ${list.size - 5} weitere"; textSize = 14f; setTextColor(PhoneUi.textSoft); setPadding(0, PhoneUi.dp(ctx, 10), 0, 0) })
        }
        val foot = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL; setPadding(0, PhoneUi.dp(ctx, 18), 0, 0) }
        if (MissedCalls.remindersOn(ctx)) {
            foot.addView(button(ctx, "Verschieben (3 Std.)", PhoneUi.blue) { MissedCalls.snooze(ctx) }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).also { it.marginEnd = PhoneUi.dp(ctx, 8) })
        }
        foot.addView(button(ctx, "Schließen", PhoneUi.grey) { dismiss() }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        col.addView(foot)
        val card = ScrollView(ctx).apply {
            background = GradientDrawable().apply {
                setColor(Color.rgb(28, 36, 46))
                cornerRadius = PhoneUi.dp(ctx, 20).toFloat()
                setStroke(PhoneUi.dp(ctx, 1), Color.rgb(90, 110, 130))
            }
            setPadding(p, p, p, p)
            addView(col)
        }
        val m = ctx.resources.displayMetrics
        val lp = WindowManager.LayoutParams(
            (m.widthPixels * 0.9f).toInt().coerceAtMost(PhoneUi.dp(ctx, 440)),
            ViewGroup.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.CENTER }
        val w = ctx.getSystemService(WindowManager::class.java)
        w.addView(card, lp)
        wm = w
        view = card
        // Steht es unbeachtet da, räumt es sich nach 10 Minuten selbst weg; die nächste Erinnerung holt es wieder.
        handler.postDelayed(autoClose, 10 * 60 * 1000L)
    }
}
