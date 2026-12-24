package com.adilhanney.saber

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Hält Feder bei langen Ablage-Abgleichen im Vordergrund (Android beendet sonst lange Übertragungen).
 * Der Abgleich selbst läuft in Dart; der Dienst zeigt nur die Benachrichtigung und hält den Prozess am Leben.
 */
class AblageSyncService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    private var wake: PowerManager.WakeLock? = null

    private fun releaseWake() {
        wake?.let { if (it.isHeld) it.release() }
        wake = null
    }

    override fun onDestroy() {
        releaseWake()
        super.onDestroy()
    }

    // Ab Android 15 endet ein Datendienst nach 6 Stunden im Hintergrund. Ohne
    // diesen Aufruf beendet Android die ganze App mit einem Fehler.
    override fun onTimeout(startId: Int, fgsType: Int) {
        releaseWake()
        stopSelf()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        val text = intent?.getStringExtra("text") ?: "Ablage wird abgeglichen"
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Ablage-Abgleich", NotificationManager.IMPORTANCE_LOW))
        }
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val n = b.setContentTitle("Feder-Ablage")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(ID, n)
            }
            // Bildschirm aus soll die Arbeit nicht bremsen.
            if (wake == null) {
                wake = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "feder:transfer")
                    .apply {
                        setReferenceCounted(false)
                        acquire(6 * 60 * 60 * 1000L)
                    }
            }
        } catch (e: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    companion object {
        const val CHANNEL = "feder_ablage_sync"
        const val ID = 4711
        const val ACTION_STOP = "stop"

        fun start(ctx: Context, text: String) {
            val i = Intent(ctx, AblageSyncService::class.java).putExtra("text", text)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.startService(Intent(ctx, AblageSyncService::class.java).setAction(ACTION_STOP))
        }
    }
}
