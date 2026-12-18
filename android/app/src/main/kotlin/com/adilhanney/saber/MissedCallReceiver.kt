package com.adilhanney.saber

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Alarm („jede Stunde“), Tasten der Meldung und Neustart für die Erinnerung an verpasste Anrufe (Prozess ":call"). */
class MissedCallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val ctx = context.applicationContext
        try {
            when (intent.action) {
                MissedCalls.ACTION_REMIND -> MissedCalls.remind(ctx)
                MissedCalls.ACTION_CALL -> intent.getStringExtra("number")?.let { MissedCalls.call(ctx, it) }
                MissedCalls.ACTION_DELETE -> MissedCalls.delete(ctx, if (intent.hasExtra("time")) intent.getLongExtra("time", 0L) else null)
                MissedCalls.ACTION_SNOOZE -> MissedCalls.snooze(ctx)
                Intent.ACTION_BOOT_COMPLETED -> MissedCalls.reschedule(ctx)
            }
        } catch (_: Throwable) {
        }
    }
}
