package com.adilhanney.saber

import android.os.Build
import android.telecom.Call
import android.telecom.CallScreeningService

/** Schaltet vor dem Klingeln stumm, wenn Anrufe ohne Rufnummer nicht angezeigt werden sollen. Sperrt nie. */
class FederScreeningService : CallScreeningService() {
    override fun onScreenCall(callDetails: Call.Details) {
        val response = CallResponse.Builder()
        try {
            if (Build.VERSION.SDK_INT >= 29 && callDetails.callDirection == Call.Details.DIRECTION_INCOMING &&
                HiddenCalls.quiet(this, callDetails)
            ) {
                response.setSilenceCall(true)
            }
        } catch (_: Throwable) {
        }
        // Immer antworten, sonst wartet Android auf diesen Dienst.
        respondToCall(callDetails, response.build())
    }
}
