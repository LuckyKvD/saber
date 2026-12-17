package com.adilhanney.saber

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Android verlangt von einer Telefon-App eine Activity für „Nummer wählen“ (ACTION_DIAL).
 * Sie öffnet nur Feder; die Nummer wird in dieser Version noch nicht in die Wähltastatur übernommen.
 */
class DialRouterActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Throwable) {
        }
        finish()
    }
}
