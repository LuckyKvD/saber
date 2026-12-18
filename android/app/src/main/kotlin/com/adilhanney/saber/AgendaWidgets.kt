package com.adilhanney.saber

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.app.Activity
import android.widget.RemoteViewsService
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import dev.fluttercommunity.workmanager.BackgroundWorker
import java.util.concurrent.TimeUnit
import android.text.SpannableStringBuilder
import android.text.style.RelativeSizeSpan
import android.text.style.SuperscriptSpan
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/// Feder-Widgets "Aufgaben", "Termine" und "Agenda". Die Daten kommen von der Startseite
/// (Flutter) und liegen als JSON im privaten App-Speicher; das Widget fragt selbst nichts ab.
object AgendaData {
    const val PREFS = "feder_widget"
    const val KEY = "agenda_json"

    const val KIND_TASKS = "tasks"
    const val KIND_EVENTS = "events"
    const val KIND_AGENDA = "agenda"
    const val KIND_NEWS = "news"
    const val KIND_MAIL = "mail"
    const val MAIL_FLAG = "mail_widget_on"
    const val MAIL_FILE = "mail_widget.json"
    const val ACTION_OPEN_MAIL = "de.luckykvd.feder.WIDGET_MAIL"
    const val KEY_NEWS = "news_json"
    const val ACTION_NEW = "de.luckykvd.feder.WIDGET_NEW"
    /// Antippen einer Zeile: genau diesen Termin, diese Aufgabe oder diese Nachricht in Feder öffnen.
    const val ACTION_OPEN_ITEM = "de.luckykvd.feder.WIDGET_OPEN"
    const val KEY_DONE = "done_pending"
    const val KEY_DONE_OK = "done_ok"
    const val DONE_TASK_PREFIX = "feder-done|"
    private const val PENDING_MS = 15L * 60 * 1000

    fun save(context: Context, json: String) {
        // Frische Daten aus Feder: bestätigt erledigte Aufgaben kommen jetzt aus Nextcloud selbst.
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).remove(KEY_DONE_OK).apply()
        refreshAll(context)
    }

    private fun readMap(context: Context, key: String): JSONObject =
        try {
            JSONObject(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(key, null) ?: "{}")
        } catch (e: Throwable) {
            JSONObject()
        }

    /// Aufgaben, die im Widget schon abgehakt sind (noch nicht oder gerade erst in Nextcloud erledigt).
    private fun hiddenDone(context: Context): Set<String> {
        val out = HashSet<String>()
        val now = System.currentTimeMillis()
        val pending = readMap(context, KEY_DONE)
        for (k in pending.keys()) if (now - pending.optLong(k) < PENDING_MS) out.add(k)
        val ok = readMap(context, KEY_DONE_OK)
        for (k in ok.keys()) out.add(k)
        return out
    }

    /// Haken im Widget: Aufgabe sofort ausblenden und das Erledigen in Nextcloud im Hintergrund beauftragen.
    fun markDone(context: Context, href: String) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val pending = readMap(context, KEY_DONE)
        pending.put(href, System.currentTimeMillis())
        prefs.edit().putString(KEY_DONE, pending.toString()).apply()
        try {
            val net = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
            val dart = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
                .setInputData(Data.Builder().putString(BackgroundWorker.DART_TASK_KEY, DONE_TASK_PREFIX + href).build())
                .setConstraints(net)
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
                .apply {
                    // Sofort statt „irgendwann“: beschleunigte Aufträge (ab Android 12) umgehen die Wartezeiten des Energiesparens.
                    if (android.os.Build.VERSION.SDK_INT >= 31) {
                        setExpedited(androidx.work.OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                    }
                }
                .build()
            val clean = OneTimeWorkRequest.Builder(DoneCleanupWorker::class.java)
                .setInputData(Data.Builder().putString("href", href).build())
                .build()
            WorkManager.getInstance(context)
                .beginUniqueWork("feder-done-" + href.hashCode(), ExistingWorkPolicy.KEEP, dart)
                .then(clean)
                .enqueue()
        } catch (e: Throwable) {
            // Ohne Hintergrundauftrag bleibt der Haken sichtbar; die Aufgabe erscheint später wieder.
        }
        refreshAll(context)
    }

    /// Im Widget abgehakt, aber vom Hintergrundauftrag noch nicht bestätigt (älter als [minAgeMs]).
    /// Feder erledigt diese beim Öffnen selbst, falls der Hintergrundauftrag nicht lief.
    fun pendingDone(context: Context, minAgeMs: Long): List<String> {
        val now = System.currentTimeMillis()
        val pending = readMap(context, KEY_DONE)
        val out = ArrayList<String>()
        for (k in pending.keys()) if (now - pending.optLong(k) >= minAgeMs) out.add(k)
        return out
    }

    /// Nextcloud hat die Aufgabe erledigt: dauerhaft ausblenden, bis Feder frische Daten schickt.
    fun confirmDone(context: Context, href: String) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val pending = readMap(context, KEY_DONE)
        pending.remove(href)
        val ok = readMap(context, KEY_DONE_OK)
        ok.put(href, System.currentTimeMillis())
        prefs.edit().putString(KEY_DONE, pending.toString()).putString(KEY_DONE_OK, ok.toString()).apply()
        refreshAll(context)
    }

    fun saveNews(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY_NEWS, json).apply()
        refreshAll(context)
    }

    /// Mail-Widget: Daten liegen als Datei im privaten App-Speicher (Feder schreibt sie nur, solange
    /// ein Mail-Widget auf dem Startbildschirm liegt). Aufbau: {"unread": n, "items": [...]}.
    fun mailRoot(context: Context): JSONObject =
        try {
            val f = File(context.filesDir, MAIL_FILE)
            val text = f.readText()
            if (text.startsWith("{")) {
                // Alte Klartext-Datei (bis 1.22.0): nicht mehr verwenden, sofort löschen.
                f.delete()
                JSONObject()
            } else {
                JSONObject(SecureText.decrypt(text) ?: "{}")
            }
        } catch (e: Throwable) {
            JSONObject()
        }

    /** Schreibt die Mail-Daten für das Widget verschlüsselt (Schlüsselspeicher); nie im Klartext. */
    fun saveMail(context: Context, json: String) {
        try {
            File(context.filesDir, MAIL_FILE).writeText(SecureText.encrypt(json))
        } catch (e: Throwable) {
            // lieber keine Daten im Widget als Klartext auf der Platte
        }
    }

    fun mailEnabled(context: Context) {
        try {
            File(context.filesDir, MAIL_FLAG).writeText("1")
        } catch (e: Throwable) {
            // ohne Marke schreibt Feder keine Mail-Daten, das Widget bleibt leer
        }
    }

    fun mailDisabled(context: Context) {
        try {
            File(context.filesDir, MAIL_FLAG).delete()
            File(context.filesDir, MAIL_FILE).delete()
        } catch (e: Throwable) {
            // nichts tun
        }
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
        val wx: String = "",
        val href: String = "",
        val task: Boolean = false,
        val id: String = ""
    )

    private fun items(arr: JSONArray?, task: Boolean): List<Item> {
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
                    o.optString("w"),
                    o.optString("h"),
                    task,
                    o.optString("i")
                )
            )
        }
        return out
    }

    fun itemsFor(context: Context, kind: String): List<Item> {
        if (kind == KIND_MAIL) return items(mailRoot(context).optJSONArray("items"), false)
        val root = load(context)
        val hidden = hiddenDone(context)
        if (kind == KIND_NEWS) {
            val arr = try {
                JSONArray(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_NEWS, null) ?: "[]")
            } catch (e: Throwable) {
                JSONArray()
            }
            return items(arr, false)
        }
        return when (kind) {
            KIND_TASKS -> items(root.optJSONArray("tasks"), true).filter { it.href !in hidden }
            KIND_EVENTS -> items(root.optJSONArray("events"), false)
            else -> {
                val ev = items(root.optJSONArray("events"), false)
                val ta = items(root.optJSONArray("tasks"), true).filter { it.key < 253370000000000L && it.href !in hidden }
                (ev + ta).sortedBy { it.key }
            }
        }
    }

    private val providers = listOf(
        KIND_TASKS to TasksWidget::class.java,
        KIND_EVENTS to EventsWidget::class.java,
        KIND_AGENDA to AgendaWidget::class.java,
        KIND_NEWS to NewsWidget::class.java,
        KIND_MAIL to MailWidget::class.java
    )

    fun refreshAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for ((_, cls) in providers) {
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) continue
            val kind = providers.first { it.second == cls }.first
            for (id in ids) manager.updateAppWidget(id, buildViews(context, kind, id))
            manager.notifyAppWidgetViewDataChanged(ids, R.id.agenda_list)
        }
    }

    fun homeWx(context: Context): String = load(context).optString("wx")

    fun tileText(tm: String, ts: String): CharSequence {
        val sp = SpannableStringBuilder(tm)
        if (ts.isNotEmpty()) {
            val start = sp.length
            sp.append(ts)
            sp.setSpan(SuperscriptSpan(), start, sp.length, 0)
            sp.setSpan(RelativeSizeSpan(0.6f), start, sp.length, 0)
        }
        return sp
    }

    fun readable(color: Int): Int {
        val r = (color shr 16) and 0xFF
        val g = (color shr 8) and 0xFF
        val b = color and 0xFF
        val lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        return if (lum > 0.62) 0xFF111111.toInt() else 0xFFFFFFFF.toInt()
    }

    fun buildViews(context: Context, kind: String, widgetId: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.agenda_widget)
        val now = java.util.Calendar.getInstance()
        if (kind == KIND_NEWS || kind == KIND_MAIL) {
            views.setViewVisibility(R.id.agenda_daynum, View.GONE)
            views.setViewVisibility(R.id.agenda_weekday, View.GONE)
            val unread = if (kind == KIND_MAIL) mailRoot(context).optInt("unread", 0) else 0
            views.setTextViewText(
                R.id.agenda_month,
                if (kind == KIND_MAIL) (if (unread > 0) "E-Mail · $unread ungelesen" else "E-Mail") else "Nachrichten"
            )
            if (kind == KIND_MAIL) views.setTextViewText(R.id.agenda_empty, "Keine Mails.\nFeder öffnen, um zu laden.")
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
            if (kind == KIND_MAIL) action = ACTION_OPEN_MAIL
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
        // Scrollbare Liste: Zeilen liefert AgendaListService.
        val svc = Intent(context, AgendaListService::class.java).apply {
            putExtra("kind", kind)
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            data = Uri.parse(this.toUri(Intent.URI_INTENT_SCHEME))
        }
        views.setRemoteAdapter(R.id.agenda_list, svc)
        views.setEmptyView(R.id.agenda_list, R.id.agenda_empty)
        val rowIntent = Intent(context, WidgetRowActivity::class.java)
        val template = PendingIntent.getActivity(
            context, widgetId * 100 + 90, rowIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        )
        views.setPendingIntentTemplate(R.id.agenda_list, template)
        return views
    }
}

abstract class AgendaWidgetBase(private val kind: String) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) manager.updateAppWidget(id, AgendaData.buildViews(context, kind, id))
        // Liste neu einlesen (Mail-Daten kommen als Datei, auch wenn Feder im Hintergrund abgerufen hat).
        manager.notifyAppWidgetViewDataChanged(appWidgetIds, R.id.agenda_list)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, appWidgetId: Int, newOptions: android.os.Bundle) {
        manager.updateAppWidget(appWidgetId, AgendaData.buildViews(context, kind, appWidgetId))
    }
}

class TasksWidget : AgendaWidgetBase(AgendaData.KIND_TASKS)
class EventsWidget : AgendaWidgetBase(AgendaData.KIND_EVENTS)
class AgendaWidget : AgendaWidgetBase(AgendaData.KIND_AGENDA)
class NewsWidget : AgendaWidgetBase(AgendaData.KIND_NEWS)

/// Feder-Widget "E-Mail": neueste Mails aus dem Sammeleingang. Die Marke- und Datendatei gibt es nur,
/// solange mindestens ein Mail-Widget auf dem Startbildschirm liegt.
class MailWidget : AgendaWidgetBase(AgendaData.KIND_MAIL) {
    override fun onEnabled(context: Context) {
        AgendaData.mailEnabled(context)
    }

    override fun onDisabled(context: Context) {
        AgendaData.mailDisabled(context)
    }
}


/// Zeilen der scrollbaren Widget-Liste: Tagesüberschriften und Einträge.
class AgendaListService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        AgendaListFactory(applicationContext, intent.getStringExtra("kind") ?: AgendaData.KIND_AGENDA)
}

class AgendaListFactory(private val context: Context, private val kind: String) : RemoteViewsService.RemoteViewsFactory {
    private class Row(val head: String?, val item: AgendaData.Item?)

    private var rows: List<Row> = emptyList()

    override fun onCreate() {}

    override fun onDataSetChanged() {
        val items = try {
            AgendaData.itemsFor(context, kind)
        } catch (e: Throwable) {
            emptyList()
        }
        val out = ArrayList<Row>()
        var last = ""
        for (item in items.take(120)) {
            if (item.group.isNotEmpty() && item.group != last) {
                last = item.group
                out.add(Row(item.group, null))
            }
            out.add(Row(null, item))
        }
        rows = out
    }

    override fun onDestroy() {
        rows = emptyList()
    }

    override fun getCount(): Int = rows.size

    override fun getViewAt(position: Int): RemoteViews {
        val r = rows.getOrNull(position) ?: return RemoteViews(context.packageName, R.layout.agenda_day)
        if (r.head != null) {
            val head = RemoteViews(context.packageName, R.layout.agenda_day)
            head.setTextViewText(R.id.agenda_day_label, r.head)
            return head
        }
        val item = r.item!!
        val row = RemoteViews(context.packageName, R.layout.agenda_item)
        row.setTextViewText(R.id.agenda_item_title, item.title)
        row.setTextViewText(R.id.agenda_item_sub, item.sub)
        row.setViewVisibility(R.id.agenda_item_sub, if (item.sub.isEmpty()) View.GONE else View.VISIBLE)
        val color = if (item.color == 0) 0xFF607D8B.toInt() else item.color
        if (item.tm.isEmpty()) {
            row.setViewVisibility(R.id.agenda_item_tile, View.GONE)
        } else {
            row.setViewVisibility(R.id.agenda_item_tile, View.VISIBLE)
            row.setTextViewText(R.id.agenda_item_tile, AgendaData.tileText(item.tm, item.ts))
            row.setInt(R.id.agenda_item_tile, "setBackgroundColor", color)
            row.setTextColor(R.id.agenda_item_tile, AgendaData.readable(color))
        }
        row.setTextViewText(R.id.agenda_item_wx, item.wx)
        row.setViewVisibility(R.id.agenda_item_wx, if (item.wx.isEmpty()) View.GONE else View.VISIBLE)
        val canCheck = item.task && item.href.isNotEmpty()
        row.setViewVisibility(R.id.agenda_item_check, if (canCheck) View.VISIBLE else View.GONE)
        if (canCheck) row.setOnClickFillInIntent(R.id.agenda_item_check, Intent().putExtra("done", item.href))
        val open = Intent()
        if (kind == AgendaData.KIND_MAIL) {
            // Genau diese Mail öffnen; ohne Kennung (alte Daten) nur den Mail-Reiter.
            if (item.id.isNotEmpty()) open.putExtra("open", "mail:" + item.id)
            else open.putExtra("mail", "1")
        } else if (kind == AgendaData.KIND_NEWS) {
            // Artikel in Feder öffnen; nur ohne Kennung (alte Daten) im Browser.
            if (item.id.isNotEmpty()) open.putExtra("open", "news:" + item.id)
            else if (item.url.startsWith("http")) open.putExtra("url", item.url)
        } else if (item.href.isNotEmpty()) {
            open.putExtra("open", if (item.task) "task:" + item.href else "event:" + item.href + "|" + item.key)
        }
        row.setOnClickFillInIntent(R.id.agenda_item_text, open)
        row.setOnClickFillInIntent(R.id.agenda_item_tile, open)
        return row
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 2

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = false
}

/// Antippen einer Zeile oder des Hakens im Widget: ohne eigene Oberfläche, sofort wieder weg.
class WidgetRowActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val done = intent.getStringExtra("done")
            val url = intent.getStringExtra("url")
            val mail = intent.getStringExtra("mail")
            val target = intent.getStringExtra("open")
            if (!target.isNullOrEmpty()) {
                startActivity(
                    Intent(this, MainActivity::class.java)
                        .setAction(AgendaData.ACTION_OPEN_ITEM)
                        .putExtra("target", "open:" + target)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                )
            } else if (!mail.isNullOrEmpty()) {
                startActivity(
                    Intent(this, MainActivity::class.java)
                        .setAction(AgendaData.ACTION_OPEN_MAIL)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                )
            } else if (!done.isNullOrEmpty()) {
                AgendaData.markDone(applicationContext, done)
            } else if (!url.isNullOrEmpty() && url.startsWith("http")) {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } else {
                startActivity(
                    Intent(this, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                )
            }
        } catch (e: Throwable) {
            // nichts tun
        }
        finish()
    }
}

/// Läuft nach dem erfolgreichen Erledigen in Nextcloud: Aufgabe im Widget endgültig ausblenden.
class DoneCleanupWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        val href = inputData.getString("href") ?: return Result.success()
        AgendaData.confirmDone(applicationContext, href)
        return Result.success()
    }
}
