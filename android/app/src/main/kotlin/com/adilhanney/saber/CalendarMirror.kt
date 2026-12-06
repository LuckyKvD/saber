package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CalendarContract
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray

/**
 * Feder spiegelt die Termine der Startseite in einen eigenen lokalen Android-Kalender "Feder".
 * Programme, die den Android-Kalender lesen (zum Beispiel der Kalender in Android Auto,
 * Google Maps, Samsung Kalender), zeigen sie dann an. Einrichtung nur in eine Richtung:
 * Änderungen im Android-Kalender kommen nicht zurück nach Feder.
 */
class CalendarMirror(private val activity: Activity) {
    private val account = "Feder"
    private val type = CalendarContract.ACCOUNT_TYPE_LOCAL

    private fun granted() =
        activity.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED &&
            activity.checkSelfPermission(Manifest.permission.WRITE_CALENDAR) == PackageManager.PERMISSION_GRANTED

    private fun asSync(uri: Uri): Uri = uri.buildUpon()
        .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
        .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_NAME, account)
        .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_TYPE, type)
        .build()

    private fun calendarId(create: Boolean): Long? {
        val cr = activity.contentResolver
        cr.query(
            CalendarContract.Calendars.CONTENT_URI,
            arrayOf(CalendarContract.Calendars._ID),
            "${CalendarContract.Calendars.ACCOUNT_NAME}=? AND ${CalendarContract.Calendars.ACCOUNT_TYPE}=?",
            arrayOf(account, type),
            null
        )?.use { if (it.moveToFirst()) return it.getLong(0) }
        if (!create) return null
        val v = ContentValues().apply {
            put(CalendarContract.Calendars.ACCOUNT_NAME, account)
            put(CalendarContract.Calendars.ACCOUNT_TYPE, type)
            put(CalendarContract.Calendars.NAME, "feder")
            put(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, "Feder")
            put(CalendarContract.Calendars.CALENDAR_COLOR, 0xFFE3B341.toInt())
            put(CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL, CalendarContract.Calendars.CAL_ACCESS_OWNER)
            put(CalendarContract.Calendars.OWNER_ACCOUNT, account)
            put(CalendarContract.Calendars.VISIBLE, 1)
            put(CalendarContract.Calendars.SYNC_EVENTS, 1)
            put(CalendarContract.Calendars.CALENDAR_TIME_ZONE, java.util.TimeZone.getDefault().id)
        }
        val uri = cr.insert(asSync(CalendarContract.Calendars.CONTENT_URI), v) ?: return null
        return ContentUris.parseId(uri)
    }

    /** Ersetzt alle Termine des Kalenders "Feder" durch die übergebenen; gibt die Anzahl zurück. */
    private fun mirror(json: String): Int {
        val id = calendarId(true) ?: return -1
        val cr = activity.contentResolver
        cr.delete(asSync(CalendarContract.Events.CONTENT_URI), "${CalendarContract.Events.CALENDAR_ID}=?", arrayOf(id.toString()))
        val arr = JSONArray(json)
        var n = 0
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val allDay = o.optBoolean("a", false)
            val v = ContentValues().apply {
                put(CalendarContract.Events.CALENDAR_ID, id)
                put(CalendarContract.Events.TITLE, o.optString("t"))
                put(CalendarContract.Events.DTSTART, o.getLong("s"))
                put(CalendarContract.Events.DTEND, o.getLong("e"))
                put(CalendarContract.Events.ALL_DAY, if (allDay) 1 else 0)
                put(CalendarContract.Events.EVENT_TIMEZONE, if (allDay) "UTC" else java.util.TimeZone.getDefault().id)
                val loc = o.optString("l")
                if (loc.isNotEmpty()) put(CalendarContract.Events.EVENT_LOCATION, loc)
                val c = o.optLong("c", 0L)
                if (c != 0L) put(CalendarContract.Events.EVENT_COLOR, c.toInt())
            }
            if (cr.insert(asSync(CalendarContract.Events.CONTENT_URI), v) != null) n++
        }
        return n
    }

    private fun remove() {
        val id = calendarId(false) ?: return
        activity.contentResolver.delete(
            asSync(ContentUris.withAppendedId(CalendarContract.Calendars.CONTENT_URI, id)), null, null
        )
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/calmirror")
            .setMethodCallHandler { call, result ->
                try {
                    if (!granted()) {
                        result.error("denied", "Kalender-Erlaubnis fehlt", null)
                        return@setMethodCallHandler
                    }
                    when (call.method) {
                        "mirror" -> result.success(mirror(call.argument<String>("json") ?: "[]"))
                        "remove" -> {
                            remove()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("failed", e.message, null)
                }
            }
    }
}
