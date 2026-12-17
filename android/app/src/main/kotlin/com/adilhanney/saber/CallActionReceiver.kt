package com.adilhanney.saber

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.telecom.Call
import android.telecom.VideoProfile

/** Tasten der Anruf-Benachrichtigung: Annehmen, Ablehnen, Auflegen (läuft im Prozess ":call"). */
class CallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val call = PhoneCalls.primary() ?: return
        try {
            when (intent.action) {
                PhoneCalls.ACTION_ANSWER -> {
                    if (PhoneCalls.stateOf(call) == Call.STATE_RINGING) call.answer(VideoProfile.STATE_AUDIO_ONLY)
                }
                PhoneCalls.ACTION_DECLINE -> {
                    if (PhoneCalls.stateOf(call) == Call.STATE_RINGING) call.reject(false, null) else call.disconnect()
                }
                PhoneCalls.ACTION_HANGUP -> call.disconnect()
            }
        } catch (_: Throwable) {
        }
    }
}
