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

        /** Apps, deren neue Nachrichten als Fenster erscheinen sollen (vom Nutzer einzeln gewählt). */
        @Volatile var alertPackages: Set<String> = emptySet()
        @Volatile var onMessage: ((Map<String, String>) -> Unit)? = null
        private val seen = LinkedHashSet<String>()
        @Volatile var instance: FederNotificationListener? = null
    }

    override fun onListenerConnected() {
        instance = this
        update()
    }

    override fun onListenerDisconnected() {
        instance = null
        counts = emptyMap()
        onChange?.invoke(counts)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        update()
        if (sbn != null) maybeAlert(sbn)
    }

    /**
     * Nur für vom Nutzer gewählte Apps: Absender und Text gehen kurz an das Fenster in Feder.
     * Der Inhalt wird weder gespeichert noch irgendwohin gesendet.
     */
    private fun maybeAlert(sbn: StatusBarNotification) {
        val own = sbn.packageName == applicationContext.packageName
        if (!own && !alertPackages.contains(sbn.packageName) && !FederPopup.apps(this).contains(sbn.packageName)) return
        val n = sbn.notification
        if (n.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_FOREGROUND_SERVICE or Notification.FLAG_GROUP_SUMMARY) != 0) return
        val extras = n.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
        if (title.isBlank() && text.isBlank()) return
        // WhatsApp & Co. senden dieselbe Meldung mehrfach: gleiche Meldung nur einmal zeigen.
        // Eigene Meldungen tragen feste Nummern; spätere mit gleichem Text sollen wieder erscheinen.
        val id = sbn.key + "|" + text.hashCode() + if (own) "|" + title.hashCode() + "|" + (sbn.postTime / 60000) else ""
        synchronized(seen) {
            if (!seen.add(id)) return
            while (seen.size > 80) seen.remove(seen.first())
        }
        FederPopup.offer(applicationContext, sbn, title, text)
        if (!own && alertPackages.contains(sbn.packageName)) onMessage?.invoke(mapOf("package" to sbn.packageName, "title" to title, "text" to text))
    }

    /**
     * Aktuell sichtbare Meldungen der vom Nutzer gewählten Apps (für die Übersicht in Erinnerungen).
     * Nur auf Abruf und nur im Arbeitsspeicher; neueste zuerst.
     */
    fun snapshotMessages(): List<Map<String, Any>> {
        val active: Array<StatusBarNotification> = (try { activeNotifications } catch (e: Throwable) { null }) ?: return emptyList()
        val allowed = alertPackages
        return active
            .filter { allowed.contains(it.packageName) }
            .filter { it.notification.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_FOREGROUND_SERVICE or Notification.FLAG_GROUP_SUMMARY) == 0 }
            .sortedByDescending { it.postTime }
            .mapNotNull { sbn ->
                val extras = sbn.notification.extras ?: return@mapNotNull null
                val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
                val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
                if (title.isBlank() && text.isBlank()) return@mapNotNull null
                mapOf("package" to sbn.packageName, "title" to title, "text" to text, "time" to sbn.postTime, "key" to sbn.key)
            }
    }

    /** Entfernt die sichtbaren Meldungen der gewählten Apps aus der Statusleiste (die Nachrichten bleiben in der App ungelesen). */
    fun dismissMessages(): Int {
        val keys = snapshotMessages().mapNotNull { it["key"] as? String }
        for (k in keys) try { cancelNotification(k) } catch (_: Throwable) {}
        return keys.size
    }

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
