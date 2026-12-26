package com.adilhanney.saber

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import kotlinx.coroutines.runBlocking
import java.io.File
import java.time.LocalDate
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * Feder-Schritte: schmales Widget (eine Zeile, auch in der kleinsten Höhe) mit den Schritten von heute auf
 * einem Balken. Das Ziel (Balkenlänge) und die Quellen stellst du in den Feder-Einstellungen ein.
 * Ein Tipp liest sofort neu. Gelesen wird im Hintergrund alle 30 Minuten (WorkManager).
 */
class StepsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        renderAll(context)
        refreshNow(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, appWidgetId: Int, newOptions: android.os.Bundle) {
        renderAll(context)
    }

    override fun onEnabled(context: Context) {
        schedule(context)
    }

    override fun onDisabled(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork(WORK_PERIODIC)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) refreshNow(context)
    }

    companion object {
        const val ACTION_REFRESH = "com.adilhanney.saber.STEPS_REFRESH"
        private const val WORK_PERIODIC = "feder_steps_periodic"
        private const val WORK_NOW = "feder_steps_now"

        fun schedule(context: Context) {
            val req = PeriodicWorkRequestBuilder<StepsWorker>(30, TimeUnit.MINUTES).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(WORK_PERIODIC, ExistingPeriodicWorkPolicy.KEEP, req)
        }

        fun refreshNow(context: Context) {
            WorkManager.getInstance(context).enqueueUniqueWork(
                WORK_NOW,
                ExistingWorkPolicy.REPLACE,
                OneTimeWorkRequestBuilder<StepsWorker>().build(),
            )
        }

        fun renderAll(context: Context) {
            val m = AppWidgetManager.getInstance(context)
            val ids = m.getAppWidgetIds(ComponentName(context, StepsWidget::class.java))
            for (id in ids) m.updateAppWidget(id, views(context))
        }

        /**
         * Von Feder geschrieben: „Datum;Schritte;Ziel“. Schritte stehen nur da, wenn ein anderes Gerät die gewählte
         * Quelle für heute ist; sonst bleibt das Feld leer und es zählt der eigene, frischere Wert.
         */
        private fun merged(context: Context): Pair<Long?, Int?> = try {
            val p = File(context.noBackupFilesDir, "health_widget.txt").readText().split(';')
            val steps = if (p[0] == LocalDate.now().toString()) p[1].toLongOrNull() else null
            steps to p[2].toIntOrNull()?.takeIf { it >= 500 }
        } catch (_: Throwable) {
            null to null
        }

        private fun fmt(n: Long): String = String.format(Locale.GERMAN, "%,d", n)

        private fun views(context: Context): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.steps_widget)
            val merged = merged(context)
            val goal = merged.second ?: HealthSteps.goal(context)
            val state = HealthSteps.storedState(context)
            val steps = merged.first ?: HealthSteps.storedTotal(context)
            val shown = if (state == "perm" || state == "nohc") 0L else steps
            val permille = (shown * 1000L / goal).coerceIn(0L, 1000L).toInt()
            v.setProgressBar(R.id.steps_bar, 1000, permille, false)
            v.setTextViewText(
                R.id.steps_value,
                when (state) {
                    "perm" -> "Zugriff?"
                    "nohc" -> "Health Connect?"
                    else -> fmt(shown)
                },
            )
            v.setTextViewText(R.id.steps_goal, fmt(goal.toLong()))
            val i = Intent(context, StepsWidget::class.java).setAction(ACTION_REFRESH)
            v.setOnClickPendingIntent(
                R.id.steps_root,
                PendingIntent.getBroadcast(context, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
            )
            return v
        }
    }
}

class StepsWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        try {
            runBlocking { HealthSteps.refresh(applicationContext) }
            try {
                runBlocking { HealthDays.writePending(applicationContext) }
            } catch (_: Throwable) {
            }
            StepsWidget.renderAll(applicationContext)
        } catch (_: Throwable) {
        }
        return Result.success()
    }
}
