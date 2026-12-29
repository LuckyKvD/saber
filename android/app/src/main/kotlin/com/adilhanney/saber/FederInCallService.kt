package com.adilhanney.saber

import android.telecom.Call
import android.telecom.CallAudioState
import android.telecom.DisconnectCause
import android.telecom.InCallService
import android.telecom.TelecomManager

/**
 * Feders Anruf-Dienst. Android bindet ihn, sobald Feder die Rolle „Telefon“ hat, und meldet
 * jeden Anruf hierher. Der Dienst läuft im Prozess ":call" (siehe AndroidManifest).
 */
class FederInCallService : InCallService() {
    override fun onCreate() {
        super.onCreate()
        PhoneCalls.attach(this)
        PhoneCalls.service = this
    }

    override fun onDestroy() {
        PhoneCalls.service = null
        PhoneCalls.releaseProximity()
        PhoneCalls.sync()
        MiniBar.remove(this)
        super.onDestroy()
    }

    override fun onCallAdded(call: Call) {
        super.onCallAdded(call)
        PhoneCalls.attach(this)
        PhoneCalls.calls.add(call)
        call.registerCallback(PhoneCalls.callback)
        if (PhoneCalls.stateOf(call) == Call.STATE_RINGING && HiddenCalls.quiet(this, call.details)) {
            PhoneCalls.quiet.add(call)
            try {
                getSystemService(TelecomManager::class.java)?.silenceRinger()
            } catch (_: Throwable) {
            }
            PhoneCalls.sync()
            return
        }
        PhoneCalls.sync()
        PhoneCalls.openUi(this)
    }

    override fun onCallRemoved(call: Call) {
        super.onCallRemoved(call)
        try {
            val cause = call.details?.disconnectCause?.code
            val number = PhoneCalls.number(call)
            if (PhoneCalls.quiet.contains(call)) {
                // Bewusst nicht angezeigt: auch keine Erinnerung an einen verpassten Anruf.
            } else if (cause == DisconnectCause.MISSED) {
                MissedCalls.record(this, number)
            } else if (number != null && PhoneCalls.wasAnswered(call)) {
                // Zurückgerufen oder angenommen: zu dieser Nummer gibt es nichts mehr zu erinnern.
                MissedCalls.clearForNumber(this, number)
            }
        } catch (_: Throwable) {
        }
        try {
            call.unregisterCallback(PhoneCalls.callback)
        } catch (_: Throwable) {
        }
        PhoneCalls.calls.remove(call)
        PhoneCalls.quiet.remove(call)
        PhoneCalls.sync()
    }

    @Deprecated("Deprecated in Java")
    override fun onCallAudioStateChanged(audioState: CallAudioState?) {
        @Suppress("DEPRECATION")
        super.onCallAudioStateChanged(audioState)
        PhoneCalls.sync()
    }

    override fun onBringToForeground(showDialpad: Boolean) {
        super.onBringToForeground(showDialpad)
        PhoneCalls.openUi(this)
    }
}
