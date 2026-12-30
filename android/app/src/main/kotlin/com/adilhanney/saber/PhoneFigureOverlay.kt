package com.adilhanney.saber

import android.content.Context
import android.graphics.PixelFormat
import android.telecom.Call
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import java.io.File

/**
 * Das Telefon-Männchen über allen Apps, solange die schmale Anruf-Leiste (MiniBar) zu sehen ist: ein
 * Vollbild-Fenster, das keine Berührung annimmt, und darüber ein nur figurgroßes Fenster zum Antippen, mit der Figur in kleinerer Größe (nicht winzig).
 * Existiert nur, wenn eine Figur geladen ist und die Freigabe „Über anderen Apps einblenden“ vorliegt.
 * Läuft im Prozess ":call", wie die MiniBar.
 */
object PhoneFigureOverlay {
    private var holder: FrameLayout? = null
    private var layer: PhoneFigureLayer? = null
    private var touch: View? = null
    private var touchParams: WindowManager.LayoutParams? = null

    fun show(ctx: Context) {
        val app = ctx.applicationContext
        if (holder != null) return
        if (!File(app.filesDir, "phone_figure_anruf.img").exists()) return
        try {
            val lp = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT,
            )
            val h = FrameLayout(app)
            app.getSystemService(WindowManager::class.java).addView(h, lp)
            holder = h
            val l = PhoneFigureLayer(app, h, 0.5f)
            l.onMove = { x, y, w, ht, visible -> follow(app, x, y, w, ht, visible) }
            layer = l
        } catch (_: Throwable) {
            hide(app)
        }
    }

    /** Das Berührungsfenster liegt immer genau auf der Figur; ist sie nicht zu sehen, gibt es keines. */
    private fun follow(app: Context, x: Int, y: Int, w: Int, h: Int, visible: Boolean) {
        val wm = app.getSystemService(WindowManager::class.java)
        try {
            if (!visible) {
                touch?.let { wm.removeView(it) }
                touch = null
                return
            }
            val old = touchParams
            val slack = PhoneUi.dp(app, 6)
            if (touch != null && old != null && old.width == w && old.height == h && Math.abs(old.x - x) < slack && Math.abs(old.y - y) < slack) return
            val lp = WindowManager.LayoutParams(
                w,
                h,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT,
            ).apply {
                gravity = Gravity.TOP or Gravity.START
                this.x = x
                this.y = y
            }
            touchParams = lp
            val v = touch
            if (v == null) {
                val n = View(app)
                n.setOnTouchListener { _, e ->
                    if (e.actionMasked == MotionEvent.ACTION_DOWN) layer?.flee()
                    true
                }
                wm.addView(n, lp)
                touch = n
            } else {
                wm.updateViewLayout(v, lp)
            }
        } catch (_: Throwable) {
            touch = null
        }
    }

    /** Die Figur läuft nur, solange das Gespräch aktiv ist (nicht gehalten oder im Wählvorgang). */
    fun update(call: Call?) {
        val talking = call != null && PhoneCalls.stateOf(call) == Call.STATE_ACTIVE
        layer?.update(ringing = false, talking = talking)
    }

    fun hide(ctx: Context) {
        follow(ctx.applicationContext, 0, 0, 0, 0, false)
        layer?.onMove = null
        layer?.stop()
        layer = null
        val h = holder ?: return
        try {
            ctx.applicationContext.getSystemService(WindowManager::class.java).removeView(h)
        } catch (_: Throwable) {
        }
        holder = null
    }
}
