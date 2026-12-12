package com.adilhanney.saber

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Zählt je App die aktiven Benachrichtigungen (für die roten Punkte im Launcher).
 * Es wird nur Paketname und Anzahl gelesen, nie Titel oder Text, nichts wird gespeichert.
 */
class FederNotificationListener : NotificationListenerService() {
    companion object {
        @Volatile var counts: Map<String, Int> = emptyMap()
        @Volatile var onChange: ((Map<String, Int>) -> Unit)? = null
    }

    override fun onListenerConnected() = update()

    override fun onListenerDisconnected() {
        counts = emptyMap()
        onChange?.invoke(counts)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) = update()

    override fun onNotificationRemoved(sbn: StatusBarNotification?) = update()

    private fun update() {
        val active: Array<StatusBarNotification> = (try { activeNotifications } catch (e: Throwable) { null }) ?: return
        val own = applicationContext.packageName
        val single = HashMap<String, Int>()
        val summaries = HashMap<String, Int>()
        for (sbn in active) {
            val pkg = sbn.packageName
            if (pkg == own) continue
            val f = sbn.notification.flags
            // Laufende Dienste (Musik, Navigation, Download) sind keine Nachrichten.
            if (f and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_FOREGROUND_SERVICE) != 0) continue
            if (f and Notification.FLAG_GROUP_SUMMARY != 0) {
                summaries[pkg] = (summaries[pkg] ?: 0) + 1
            } else {
                single[pkg] = (single[pkg] ?: 0) + 1
            }
        }
        // Nur eine Sammelmeldung ohne Einzelmeldungen zählt als eine.
        for (pkg in summaries.keys) if (!single.containsKey(pkg)) single[pkg] = 1
        counts = single
        onChange?.invoke(single)
    }
}
