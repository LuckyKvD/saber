package com.adilhanney.saber

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import android.os.SystemClock
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Wächter: Dart meldet alle paar Sekunden „es wurde gezeichnet“ (nach einem erzwungenen Bild). Bleibt die Meldung
 * im Vordergrund zu lange aus, hängt die Oberfläche; dann beendet sich der Prozess. Ist Feder der Startbildschirm,
 * startet Android ihn von selbst neu; sonst genügt der nächste Start.
 *
 * Bewusst einfach und mit Bremse: höchstens zwei Neustarts in zehn Minuten, danach gibt der Wächter auf,
 * damit nie eine Neustart-Schleife entsteht. Er arbeitet auf einem eigenen Thread, damit auch ein hängender
 * Hauptthread erkannt wird. Er erkennt NICHT, wenn gezeichnet wird, aber der Inhalt falsch ist (zum Beispiel leer).
 */
class RenderWatchdog(private val activity: Activity) {
    private val prefs = activity.getSharedPreferences("feder_watchdog", Context.MODE_PRIVATE)
    private val thread = HandlerThread("feder-watchdog").also { it.start() }
    private val handler = Handler(thread.looper)

    @Volatile private var enabled = false
    @Volatile private var resumed = false
    @Volatile private var lastBeat = SystemClock.elapsedRealtime()
    private var running = false

    private val check = object : Runnable {
        override fun run() {
            val now = SystemClock.elapsedRealtime()
            if (enabled && resumed && now - lastBeat > STALL_MS) {
                if (decideRestart(System.currentTimeMillis())) {
                    // Zeit merken, damit Dart beim nächsten Start „Wächter hat neu gestartet“ ins Protokoll schreiben kann.
                    prefs.edit().putLong("last_restart", System.currentTimeMillis())
                        .putString("last_reason", "Keine Zeichenmeldung seit ${(now - lastBeat) / 1000} s").commit()
                    Process.killProcess(Process.myPid())
                    return
                } else {
                    // Aufgegeben: kein weiterer Versuch in diesem Prozess.
                    enabled = false
                    return
                }
            }
            handler.postDelayed(this, CHECK_MS)
        }
    }

    /** Höchstens zwei Neustarts in zehn Minuten (gespeichert, übersteht den Neustart). */
    private fun decideRestart(nowWall: Long): Boolean {
        val recent = (prefs.getString("history", "") ?: "")
            .split(',').mapNotNull { it.toLongOrNull() }.filter { nowWall - it < WINDOW_MS }
        if (recent.size >= MAX_RESTARTS) {
            prefs.edit().putString("history", recent.joinToString(",")).putString("last_reason", "Wächter hat aufgegeben (zu viele Neustarts)").commit()
            return false
        }
        prefs.edit().putString("history", (recent + nowWall).joinToString(",")).commit()
        return true
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/watchdog")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "beat" -> {
                        // „on“ steht in jeder Meldung, damit auch eine neu erzeugte Aktivität den Wächter wieder einschaltet.
                        lastBeat = SystemClock.elapsedRealtime()
                        enabled = call.argument<Boolean>("on") ?: false
                        if (enabled && !running) {
                            running = true
                            handler.postDelayed(check, CHECK_MS)
                        }
                        result.success(null)
                    }
                    "lastRestart" -> {
                        val t = prefs.getLong("last_restart", 0L)
                        result.success(
                            if (t == 0L) null else mapOf("time" to t, "reason" to (prefs.getString("last_reason", "") ?: "")),
                        )
                        prefs.edit().remove("last_restart").apply()
                    }
                    "refreshInsets" -> {
                        // Wie nach einer Drehung: Fensterränder neu berechnen lassen.
                        activity.runOnUiThread {
                            val v = activity.window.decorView
                            v.requestApplyInsets()
                            v.requestLayout()
                        }
                        result.success(null)
                    }
                    "imeVisible" -> {
                        // Zeigt Android wirklich eine Tastatur? Fehlt die Auskunft, kommt null zurück.
                        activity.runOnUiThread {
                            val insets = androidx.core.view.ViewCompat.getRootWindowInsets(activity.window.decorView)
                            result.success(insets?.isVisible(androidx.core.view.WindowInsetsCompat.Type.ime()))
                        }
                    }
                    "restart" -> {
                        // Geordneter Neustart (Dart hat vorher gespeichert). Zählt nicht zur Wächter-Bremse.
                        prefs.edit().putLong("last_restart", System.currentTimeMillis())
                            .putString("last_reason", "Neustart über die Einstellungen").commit()
                        enabled = false
                        result.success(null)
                        try {
                            // Als Reserve, falls Feder nicht der Startbildschirm ist: Start über einen Wecker.
                            val launch = activity.packageManager.getLaunchIntentForPackage(activity.packageName)
                            if (launch != null) {
                                launch.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                                val pi = android.app.PendingIntent.getActivity(
                                    activity, 4711, launch,
                                    android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT,
                                )
                                val am = activity.getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager
                                am.set(android.app.AlarmManager.RTC, System.currentTimeMillis() + 700, pi)
                            }
                        } catch (_: Exception) {
                        }
                        handler.postDelayed({ Process.killProcess(Process.myPid()) }, 400)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    fun onResume() {
        lastBeat = SystemClock.elapsedRealtime() // Schonfrist nach dem Zurückkehren
        resumed = true
    }

    fun onPause() {
        resumed = false
    }

    fun dispose() {
        enabled = false
        handler.removeCallbacksAndMessages(null)
        thread.quitSafely()
    }

    private companion object {
        const val CHECK_MS = 5_000L
        const val STALL_MS = 25_000L
        const val WINDOW_MS = 10 * 60_000L
        const val MAX_RESTARTS = 2
    }
}
