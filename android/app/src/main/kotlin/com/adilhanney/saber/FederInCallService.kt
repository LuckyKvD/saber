package com.adilhanney.saber

import android.telecom.Call
import android.telecom.CallAudioState
import android.telecom.InCallService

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
        PhoneCalls.sync()
        PhoneCalls.openUi(this)
    }

    override fun onCallRemoved(call: Call) {
        super.onCallRemoved(call)
        try {
            call.unregisterCallback(PhoneCalls.callback)
        } catch (_: Throwable) {
        }
        PhoneCalls.calls.remove(call)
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
