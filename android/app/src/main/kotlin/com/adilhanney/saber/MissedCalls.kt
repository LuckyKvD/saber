package com.adilhanney.saber

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.telecom.TelecomManager
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Verpasste Anrufe: Feder ist die Telefon-App und muss sie selbst melden. Jeder verpasste Anruf wird gemerkt
 * (nur auf dem Gerät, in den privaten Einstellungen der App), sofort gemeldet und dann jede Stunde erneut,
 * mit Fenster in der Mitte, bis er gelöscht oder zurückgerufen ist. Läuft komplett im Prozess ":call".
 */
object MissedCalls {
    const val CHANNEL = "feder_missed"
    const val NOTIFICATION_ID = 7312
    const val ACTION_REMIND = "com.adilhanney.saber.MISSED_REMIND"
    const val ACTION_CALL = "com.adilhanney.saber.MISSED_CALL"
    const val ACTION_DELETE = "com.adilhanney.saber.MISSED_DELETE"
    const val ACTION_SNOOZE = "com.adilhanney.saber.MISSED_SNOOZE"

    /** Wie oft erinnert wird, und um wie viel „Verschieben“ die nächste Erinnerung schiebt. */
    const val HOUR_MS = 60 * 60 * 1000L
    const val SNOOZE_MS = 3 * HOUR_MS

    /** Marker-Datei: gibt es sie, sind die stündlichen Erinnerungen aus (schreibt die Flutter-Seite). */
    const val OFF_FILE = "missed_reminder_off"

    class Entry(val number: String, val time: Long)

    private const val PREFS = "feder_missed"

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** „Nicht stören“ in jeder Stufe: dann kein Fenster (die Meldung stellt Android stumm). */
    fun doNotDisturbOn(ctx: Context): Boolean = try {
        val f = ctx.getSystemService(NotificationManager::class.java).currentInterruptionFilter
        f != NotificationManager.INTERRUPTION_FILTER_ALL && f != NotificationManager.INTERRUPTION_FILTER_UNKNOWN
    } catch (_: Throwable) {
        false
    }

    fun remindersOn(ctx: Context): Boolean = !File(ctx.filesDir, OFF_FILE).exists()

    fun entries(ctx: Context): List<Entry> = try {
        val p = prefs(ctx)
        val enc = p.getString("enc", null)
        val json = if (enc != null) {
            SecureText.decrypt(enc) ?: "[]"
        } else {
            // Alte, unverschlüsselte Liste (bis 1.22.0): einmal lesen, verschlüsselt neu ablegen, Klartext löschen.
            val old = p.getString("list", null)
            if (old != null) {
                try {
                    p.edit().putString("enc", SecureText.encrypt(old)).remove("list").commit()
                } catch (_: Throwable) {
                }
            }
            old ?: "[]"
        }
        val a = JSONArray(json)
        (0 until a.length()).map { val o = a.getJSONObject(it); Entry(o.optString("n"), o.optLong("t")) }
    } catch (_: Throwable) {
        emptyList()
    }

    private fun save(ctx: Context, list: List<Entry>) {
        val a = JSONArray()
        for (e in list) a.put(JSONObject().put("n", e.number).put("t", e.time))
        // Nie im Klartext ablegen: schlägt die Verschlüsselung fehl, wird nichts gespeichert.
        val enc = try {
            SecureText.encrypt(a.toString())
        } catch (_: Throwable) {
            return
        }
        prefs(ctx).edit().putString("enc", enc).remove("list").commit()
    }

    /** Letzte neun Ziffern: gleiche Nummer, egal ob mit +49, 0049 oder 0 geschrieben. */
    fun tail(number: String): String = number.filter { it.isDigit() }.takeLast(9)

    fun name(ctx: Context, e: Entry): String =
        if (e.number.isBlank()) "Unbekannter Anrufer" else PhoneCalls.contactName(ctx, e.number) ?: e.number

    fun ago(now: Long, t: Long): String {
        val min = ((now - t) / 60000).coerceAtLeast(0)
        return when {
            min < 1 -> "gerade eben"
            min < 60 -> "vor $min Min."
            min < 24 * 60 -> "vor ${min / 60} Std."
            else -> "vor ${min / (24 * 60)} Tg."
        }
    }

    /** Ein Anruf wurde verpasst: merken, melden, nächste Erinnerung planen. */
    fun record(ctx: Context, number: String?, time: Long = System.currentTimeMillis()) {
        val list = entries(ctx).toMutableList()
        list.add(Entry(number ?: "", time))
        save(ctx, list)
        post(ctx)
        if (remindersOn(ctx)) schedule(ctx, HOUR_MS)
    }

    /** Wurde die Nummer zurückgerufen (oder angenommen): Eintrag und Erinnerung weg. */
    fun clearForNumber(ctx: Context, number: String) {
        val t = tail(number)
        if (t.length < 5) return
        val list = entries(ctx)
        val rest = list.filter { tail(it.number) != t }
        if (rest.size != list.size) afterChange(ctx, rest)
    }

    fun delete(ctx: Context, time: Long?) {
        val list = entries(ctx)
        afterChange(ctx, if (time == null) emptyList() else list.filter { it.time != time })
    }

    private fun afterChange(ctx: Context, rest: List<Entry>) {
        save(ctx, rest)
        if (rest.isEmpty()) {
            cancelAlarm(ctx)
            ctx.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
            MissedCallAlert.dismiss()
        } else {
            post(ctx)
            MissedCallAlert.refresh(ctx)
        }
    }

    fun call(ctx: Context, number: String) {
        try {
            ctx.getSystemService(TelecomManager::class.java).placeCall(Uri.fromParts("tel", number, null), null)
            clearForNumber(ctx, number)
        } catch (_: Throwable) {
        }
    }

    /** „Verschieben“: nächste Erinnerung erst in drei Stunden. */
    fun snooze(ctx: Context) {
        MissedCallAlert.dismiss()
        if (entries(ctx).isNotEmpty() && remindersOn(ctx)) schedule(ctx, SNOOZE_MS)
    }

    /** Erinnerung fällig (Alarm, Neustart): erneut melden und die nächste planen. */
    fun remind(ctx: Context) {
        if (entries(ctx).isEmpty()) {
            cancelAlarm(ctx)
            return
        }
        post(ctx)
        MissedCallAlert.show(ctx)
        if (remindersOn(ctx)) schedule(ctx, HOUR_MS)
    }

    /** Nach Neustart: Alarm war weg. Fällige Erinnerung bald, sonst volle Stunde. */
    fun reschedule(ctx: Context) {
        if (entries(ctx).isNotEmpty() && remindersOn(ctx)) schedule(ctx, 5 * 60 * 1000L)
    }

    private fun alarmIntent(ctx: Context) =
        PendingIntent.getBroadcast(
            ctx,
            1,
            Intent(ctx, MissedCallReceiver::class.java).setAction(ACTION_REMIND),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Ungefähre Alarme genügen („jede Stunde“), brauchen keine Sonderfreigabe und schonen den Akku. */
    private fun schedule(ctx: Context, delay: Long) {
        try {
            ctx.getSystemService(AlarmManager::class.java)
                .setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, System.currentTimeMillis() + delay, alarmIntent(ctx))
        } catch (_: Throwable) {
        }
    }

    private fun cancelAlarm(ctx: Context) {
        try {
            ctx.getSystemService(AlarmManager::class.java).cancel(alarmIntent(ctx))
        } catch (_: Throwable) {
        }
    }

    private fun action(ctx: Context, label: String, action: String, code: Int, number: String? = null): Notification.Action {
        val i = Intent(ctx, MissedCallReceiver::class.java).setAction(action)
        if (number != null) i.putExtra("number", number)
        val pi = PendingIntent.getBroadcast(ctx, code, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return Notification.Action.Builder(null, label, pi).build()
    }

    /** Meldung in der Leiste (Android stellt sie bei „Nicht stören“ selbst stumm). */
    fun post(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        val list = entries(ctx)
        if (list.isEmpty()) {
            nm.cancel(NOTIFICATION_ID)
            return
        }
        if (nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Verpasste Anrufe", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Verpasste Anrufe, stündlich wiederholt bis zum Löschen"
                    lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                },
            )
        }
        val now = System.currentTimeMillis()
        val newest = list.last()
        val lines = list.takeLast(6).reversed().joinToString("\n") { "${name(ctx, it)} · ${ago(now, it.time)}" }
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let {
            PendingIntent.getActivity(ctx, 2, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        val b = Notification.Builder(ctx, CHANNEL)
            .setSmallIcon(android.R.drawable.sym_call_missed)
            .setContentTitle(if (list.size == 1) "Verpasster Anruf" else "${list.size} verpasste Anrufe")
            .setContentText("${name(ctx, newest)} · ${ago(now, newest.time)}")
            .setStyle(Notification.BigTextStyle().bigText(lines))
            .setCategory(Notification.CATEGORY_MISSED_CALL)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setWhen(newest.time)
            .setShowWhen(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(false)
        if (open != null) b.setContentIntent(open)
        if (newest.number.isNotBlank()) b.addAction(action(ctx, "Anrufen", ACTION_CALL, 3, newest.number))
        b.addAction(action(ctx, "Löschen", ACTION_DELETE, 4))
        if (remindersOn(ctx)) b.addAction(action(ctx, "Verschieben", ACTION_SNOOZE, 5))
        nm.notify(NOTIFICATION_ID, b.build())
    }
}
