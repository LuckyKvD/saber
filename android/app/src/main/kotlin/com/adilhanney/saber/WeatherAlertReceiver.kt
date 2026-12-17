package com.adilhanney.saber

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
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
import android.widget.TextView

/**
 * Wetterwarnung als Fenster in der Mitte, über allen Apps (nur für den Standort; die Flutter-Seite
 * schickt den Auftrag aus dem Hintergrundlauf). Läuft im Prozess ":call" wie die Mini-Leiste.
 * Kein Fenster bei „Nicht stören“ und ohne die Freigabe „Über anderen Apps einblenden“.
 */
class WeatherAlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        try {
            show(context.applicationContext, intent.getStringExtra("title") ?: "Wetterwarnung", intent.getStringArrayListExtra("lines")?.toTypedArray() ?: emptyArray())
        } catch (_: Throwable) {
        }
    }

    companion object {
        private val handler = Handler(Looper.getMainLooper())
        private var view: View? = null
        private var wm: WindowManager? = null
        private val autoClose = Runnable { dismiss() }

        /** `true` bei „Nicht stören“ in jeder Stufe (auch „nur Wecker“). */
        fun doNotDisturb(ctx: Context): Boolean = try {
            val f = ctx.getSystemService(NotificationManager::class.java).currentInterruptionFilter
            f != NotificationManager.INTERRUPTION_FILTER_ALL && f != NotificationManager.INTERRUPTION_FILTER_UNKNOWN
        } catch (_: Throwable) {
            false
        }

        fun dismiss() {
            handler.removeCallbacks(autoClose)
            val v = view ?: return
            view = null
            try {
                wm?.removeView(v)
            } catch (_: Throwable) {
            }
        }

        fun show(ctx: Context, title: String, lines: Array<String>) {
            if (lines.isEmpty() || doNotDisturb(ctx) || !Settings.canDrawOverlays(ctx)) return
            dismiss()
            val card = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                background = GradientDrawable().apply {
                    setColor(Color.rgb(28, 36, 46))
                    cornerRadius = PhoneUi.dp(ctx, 20).toFloat()
                    setStroke(PhoneUi.dp(ctx, 1), Color.rgb(90, 110, 130))
                }
                val p = PhoneUi.dp(ctx, 20)
                setPadding(p, p, p, p)
                addView(
                    TextView(ctx).apply {
                        text = title
                        textSize = 20f
                        setTextColor(Color.WHITE)
                        setTypeface(typeface, android.graphics.Typeface.BOLD)
                    },
                )
                for (l in lines) {
                    addView(
                        TextView(ctx).apply {
                            text = l
                            textSize = 17f
                            setTextColor(Color.rgb(220, 226, 232))
                            setPadding(0, PhoneUi.dp(ctx, 10), 0, 0)
                        },
                    )
                }
                addView(
                    Button(ctx).apply {
                        text = "OK"
                        setOnClickListener { dismiss() }
                        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).also {
                            it.topMargin = PhoneUi.dp(ctx, 16)
                        }
                    },
                )
            }
            val width = (ctx.resources.displayMetrics.widthPixels * 0.86f).toInt().coerceAtMost(PhoneUi.dp(ctx, 420))
            val lp = WindowManager.LayoutParams(
                width,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
                PixelFormat.TRANSLUCENT,
            ).apply { gravity = Gravity.CENTER }
            val w = ctx.getSystemService(WindowManager::class.java)
            w.addView(card, lp)
            wm = w
            view = card
            handler.postDelayed(autoClose, 10 * 60 * 1000L)
        }
    }
}
