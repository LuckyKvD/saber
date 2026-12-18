package com.adilhanney.saber

import android.content.Context
import android.graphics.PixelFormat
import android.telecom.Call
import android.view.WindowManager
import android.widget.FrameLayout
import java.io.File

/**
 * Das Telefon-Männchen über allen Apps, solange die schmale Anruf-Leiste (MiniBar) zu sehen ist: ein
 * Vollbild-Fenster, das keine Berührung annimmt, mit der Figur in kleinerer Größe (nicht winzig).
 * Existiert nur, wenn eine Figur geladen ist und die Freigabe „Über anderen Apps einblenden“ vorliegt.
 * Läuft im Prozess ":call", wie die MiniBar.
 */
object PhoneFigureOverlay {
    private var holder: FrameLayout? = null
    private var layer: PhoneFigureLayer? = null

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
            layer = PhoneFigureLayer(app, h, 0.5f)
        } catch (_: Throwable) {
            hide(app)
        }
    }

    /** Die Figur läuft nur, solange das Gespräch aktiv ist (nicht gehalten oder im Wählvorgang). */
    fun update(call: Call?) {
        val talking = call != null && PhoneCalls.stateOf(call) == Call.STATE_ACTIVE
        layer?.update(ringing = false, talking = talking)
    }

    fun hide(ctx: Context) {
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
