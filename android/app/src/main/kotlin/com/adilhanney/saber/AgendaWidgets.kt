package com.adilhanney.saber

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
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

    data class Item(val title: String, val sub: String, val color: Int, val key: Long, val url: String = "")

    private fun items(arr: JSONArray?, label: String?): List<Item> {
        if (arr == null) return emptyList()
        val out = ArrayList<Item>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val sub = o.optString("s")
            out.add(
                Item(
                    o.optString("t"),
                    if (label != null) "$label · $sub" else sub,
                    o.optLong("c", 0L).toInt(),
                    o.optLong("k", Long.MAX_VALUE),
                    o.optString("u")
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

    fun title(kind: String) = when (kind) {
        KIND_TASKS -> "Aufgaben"
        KIND_EVENTS -> "Termine"
        KIND_NEWS -> "Nachrichten"
        else -> "Agenda"
    }

    private const val MAX_ROWS = 12

    fun buildViews(context: Context, kind: String, widgetId: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.agenda_widget)
        views.setTextViewText(R.id.agenda_title, title(kind))
        val open = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val openPending = PendingIntent.getActivity(
            context, widgetId, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        views.setOnClickPendingIntent(R.id.agenda_title, openPending)
        views.setOnClickPendingIntent(R.id.agenda_empty, openPending)
        views.removeAllViews(R.id.agenda_rows)
        val items = try {
            itemsFor(context, kind).take(MAX_ROWS)
        } catch (e: Throwable) {
            emptyList()
        }
        views.setViewVisibility(R.id.agenda_empty, if (items.isEmpty()) View.VISIBLE else View.GONE)
        for ((i, item) in items.withIndex()) {
            val row = RemoteViews(context.packageName, R.layout.agenda_item)
            row.setTextViewText(R.id.agenda_item_title, item.title)
            row.setTextViewText(R.id.agenda_item_sub, item.sub)
            val color = if (item.color == 0) 0xFF607D8B.toInt() else item.color
            row.setInt(R.id.agenda_item_bar, "setBackgroundColor", color)
            row.setViewVisibility(R.id.agenda_item_sub, if (item.sub.isEmpty()) View.GONE else View.VISIBLE)
            val pending = if (kind == KIND_NEWS && item.url.startsWith("http")) {
                PendingIntent.getActivity(
                    context, widgetId * 100 + i,
                    Intent(Intent.ACTION_VIEW, Uri.parse(item.url)).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            } else openPending
            row.setOnClickPendingIntent(R.id.agenda_item_root, pending)
            views.addView(R.id.agenda_rows, row)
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
