package com.adilhanney.saber

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import java.io.File
import java.time.LocalDate
import java.time.YearMonth
import java.time.temporal.ChronoUnit

/** Feder-Geburtstage: die nächsten Geburtstage aus den Kontakten. Die Tage zählt das Widget selbst. */
class BirthdayWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) = renderAll(context)

    companion object {
        private val rows = intArrayOf(R.id.bday_1, R.id.bday_2, R.id.bday_3, R.id.bday_4, R.id.bday_5, R.id.bday_6)

        fun renderAll(context: Context) {
            val m = AppWidgetManager.getInstance(context)
            val ids = m.getAppWidgetIds(ComponentName(context, BirthdayWidget::class.java))
            if (ids.isEmpty()) return
            val v = views(context)
            for (id in ids) m.updateAppWidget(id, v)
        }

        private fun next(today: LocalDate, month: Int, day: Int): LocalDate {
            fun inYear(y: Int) = LocalDate.of(y, month, minOf(day, YearMonth.of(y, month).lengthOfMonth()))
            val d = inYear(today.year)
            return if (d.isBefore(today)) inYear(today.year + 1) else d
        }

        private fun entries(context: Context): List<String> = try {
            val today = LocalDate.now()
            val a = JSONArray(File(context.noBackupFilesDir, "birthdays.json").readText())
            (0 until a.length()).map {
                val o = a.getJSONObject(it)
                val date = next(today, o.getInt("m"), o.getInt("d"))
                val year = o.optInt("y", 0)
                val age = if (year in 1..<date.year) " (${date.year - year})" else ""
                val days = ChronoUnit.DAYS.between(today, date)
                val whenText = when (days) {
                    0L -> "🎉 heute"
                    1L -> "morgen"
                    else -> "${date.dayOfMonth}.${date.monthValue}."
                }
                Triple(days, o.getString("n"), "$whenText · ${o.getString("n")}$age")
            }.sortedWith(compareBy({ it.first }, { it.second })).map { it.third }
        } catch (_: Throwable) {
            emptyList()
        }

        private fun views(context: Context): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.birthday_widget)
            val list = entries(context)
            rows.forEachIndexed { i, id ->
                val text = list.getOrNull(i) ?: if (i == 0) "Noch keine Geburtstage. Feder einmal öffnen." else null
                v.setViewVisibility(id, if (text == null) View.GONE else View.VISIBLE)
                if (text != null) v.setTextViewText(id, text)
            }
            val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            v.setOnClickPendingIntent(R.id.bday_root, PendingIntent.getActivity(context, 7100, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            return v
        }
    }
}
