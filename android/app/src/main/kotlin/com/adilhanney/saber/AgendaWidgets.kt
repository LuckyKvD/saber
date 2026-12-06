package com.adilhanney.saber

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.text.SpannableStringBuilder
import android.text.style.RelativeSizeSpan
import android.text.style.SuperscriptSpan
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/// Feder-Widgets "Aufgaben", "Termine" und "Agenda". Die Daten kommen von der Startseite
/// (Flutter) und liegen als JSON im privaten App-Speicher; das Widget fragt selbst nichts ab.
object AgendaData {
    const val PREFS = "feder_widget"
    const val KEY = "agenda_json"

    const val KIND_TASKS = "tasks"
    const val KIND_EVENTS = "events"
    const val KIND_AGENDA = "agenda"
    const val KIND_NEWS = "news"
    const val KEY_NEWS = "news_json"
    const val ACTION_NEW = "de.luckykvd.feder.WIDGET_NEW"

    fun save(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).apply()
        refreshAll(context)
    }

    fun saveNews(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY_NEWS, json).apply()
        refreshAll(context)
    }

    private fun load(context: Context): JSONObject =
        try {
            JSONObject(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null) ?: "{}")
        } catch (e: Throwable) {
            JSONObject()
        }

    data class Item(
        val title: String,
        val sub: String,
        val color: Int,
        val key: Long,
        val url: String = "",
        val group: String = "",
        val tm: String = "",
        val ts: String = "",
        val wx: String = ""
    )

    private fun items(arr: JSONArray?, label: String?): List<Item> {
        if (arr == null) return emptyList()
        val out = ArrayList<Item>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val r = o.optString("r")
            val sub = if (r.isNotEmpty()) r else o.optString("s")
            out.add(
                Item(
                    o.optString("t"),
                    sub,
                    o.optLong("c", 0L).toInt(),
                    o.optLong("k", Long.MAX_VALUE),
                    o.optString("u"),
                    o.optString("g"),
                    o.optString("tm"),
                    o.optString("ts"),
                    o.optString("w")
                )
            )
        }
        return out
    }

    fun itemsFor(context: Context, kind: String): List<Item> {
        val root = load(context)
        if (kind == KIND_NEWS) {
            val arr = try {
                JSONArray(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_NEWS, null) ?: "[]")
            } catch (e: Throwable) {
                JSONArray()
            }
            return items(arr, null)
        }
        return when (kind) {
            KIND_TASKS -> items(root.optJSONArray("tasks"), null)
            KIND_EVENTS -> items(root.optJSONArray("events"), null)
            else -> {
                val ev = items(root.optJSONArray("events"), "Termin")
                val ta = items(root.optJSONArray("tasks"), "Aufgabe").filter { it.key < 253370000000000L }
                (ev + ta).sortedBy { it.key }
            }
        }
    }

    private val providers = listOf(
        KIND_TASKS to TasksWidget::class.java,
        KIND_EVENTS to EventsWidget::class.java,
        KIND_AGENDA to AgendaWidget::class.java,
        KIND_NEWS to NewsWidget::class.java
    )

    fun refreshAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for ((_, cls) in providers) {
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) continue
            val kind = providers.first { it.second == cls }.first
            for (id in ids) manager.updateAppWidget(id, buildViews(context, kind, id))
        }
    }

    fun homeWx(context: Context): String = load(context).optString("wx")

    private const val MAX_ROWS = 16

    private fun tileText(tm: String, ts: String): CharSequence {
        val sp = SpannableStringBuilder(tm)
        if (ts.isNotEmpty()) {
            val start = sp.length
            sp.append(ts)
            sp.setSpan(SuperscriptSpan(), start, sp.length, 0)
            sp.setSpan(RelativeSizeSpan(0.6f), start, sp.length, 0)
        }
        return sp
    }

    private fun readable(color: Int): Int {
        val r = (color shr 16) and 0xFF
        val g = (color shr 8) and 0xFF
        val b = color and 0xFF
        val lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        return if (lum > 0.62) 0xFF111111.toInt() else 0xFFFFFFFF.toInt()
    }

    fun buildViews(context: Context, kind: String, widgetId: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.agenda_widget)
        val now = java.util.Calendar.getInstance()
        if (kind == KIND_NEWS) {
            views.setViewVisibility(R.id.agenda_daynum, View.GONE)
            views.setViewVisibility(R.id.agenda_weekday, View.GONE)
            views.setTextViewText(R.id.agenda_month, "Nachrichten")
            views.setViewVisibility(R.id.agenda_add, View.GONE)
            views.setViewVisibility(R.id.agenda_weather, View.GONE)
        } else {
            val loc = java.util.Locale.GERMAN
            views.setTextViewText(R.id.agenda_daynum, java.text.SimpleDateFormat("dd", loc).format(now.time))
            views.setTextViewText(R.id.agenda_weekday, java.text.SimpleDateFormat("EEEE", loc).format(now.time))
            views.setTextViewText(R.id.agenda_month, java.text.SimpleDateFormat("MMMM", loc).format(now.time))
            views.setTextViewText(R.id.agenda_weather, homeWx(context))
            views.setViewVisibility(R.id.agenda_weather, if (homeWx(context).isEmpty()) View.GONE else View.VISIBLE)
        }
        val open = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val openPending = PendingIntent.getActivity(
            context, widgetId, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val add = Intent(context, MainActivity::class.java).apply {
            action = ACTION_NEW
            putExtra("what", if (kind == KIND_TASKS) "task" else "event")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val addPending = PendingIntent.getActivity(
            context, widgetId * 100 + 95, add,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        views.setOnClickPendingIntent(R.id.agenda_add, addPending)
        views.setOnClickPendingIntent(R.id.agenda_refresh, openPending)
        views.setOnClickPendingIntent(R.id.agenda_header_text, openPending)
        views.setOnClickPendingIntent(R.id.agenda_empty, openPending)
        views.removeAllViews(R.id.agenda_rows)
        val items = try {
            itemsFor(context, kind)
        } catch (e: Throwable) {
            emptyList()
        }
        views.setViewVisibility(R.id.agenda_empty, if (items.isEmpty()) View.VISIBLE else View.GONE)
        var rows = 0
        var lastGroup = ""
        for ((i, item) in items.withIndex()) {
            if (rows >= MAX_ROWS) break
            if (item.group.isNotEmpty() && item.group != lastGroup) {
                lastGroup = item.group
                val head = RemoteViews(context.packageName, R.layout.agenda_day)
                head.setTextViewText(R.id.agenda_day_label, item.group)
                views.addView(R.id.agenda_rows, head)
                rows++
                if (rows >= MAX_ROWS) break
            }
            val row = RemoteViews(context.packageName, R.layout.agenda_item)
            row.setTextViewText(R.id.agenda_item_title, item.title)
            row.setTextViewText(R.id.agenda_item_sub, item.sub)
            row.setViewVisibility(R.id.agenda_item_sub, if (item.sub.isEmpty()) View.GONE else View.VISIBLE)
            val color = if (item.color == 0) 0xFF607D8B.toInt() else item.color
            if (item.tm.isEmpty()) {
                row.setViewVisibility(R.id.agenda_item_tile, View.GONE)
            } else {
                row.setTextViewText(R.id.agenda_item_tile, tileText(item.tm, item.ts))
                row.setInt(R.id.agenda_item_tile, "setBackgroundColor", color)
                row.setTextColor(R.id.agenda_item_tile, readable(color))
            }
            row.setTextViewText(R.id.agenda_item_wx, item.wx)
            row.setViewVisibility(R.id.agenda_item_wx, if (item.wx.isEmpty()) View.GONE else View.VISIBLE)
            val pending = if (kind == KIND_NEWS && item.url.startsWith("http")) {
                PendingIntent.getActivity(
                    context, widgetId * 100 + i,
                    Intent(Intent.ACTION_VIEW, Uri.parse(item.url)).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            } else openPending
            row.setOnClickPendingIntent(R.id.agenda_item_root, pending)
            views.addView(R.id.agenda_rows, row)
            rows++
        }
        return views
    }
}

abstract class AgendaWidgetBase(private val kind: String) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) manager.updateAppWidget(id, AgendaData.buildViews(context, kind, id))
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, appWidgetId: Int, newOptions: android.os.Bundle) {
        manager.updateAppWidget(appWidgetId, AgendaData.buildViews(context, kind, appWidgetId))
    }
}

class TasksWidget : AgendaWidgetBase(AgendaData.KIND_TASKS)
class EventsWidget : AgendaWidgetBase(AgendaData.KIND_EVENTS)
class AgendaWidget : AgendaWidgetBase(AgendaData.KIND_AGENDA)
class NewsWidget : AgendaWidgetBase(AgendaData.KIND_NEWS)
