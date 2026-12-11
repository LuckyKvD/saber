package com.adilhanney.saber

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Einstiegspunkt für den Startbildschirm-Intent (HOME). Kein eigenes Fenster, keine Flutter-Engine:
 * Er entscheidet in Millisekunden, ob der Notfall-Startbildschirm oder Feder selbst startet, und beendet sich sofort.
 * Dadurch greift die Absturzsicherung auch, wenn Flutter beim Start abstürzt.
 */
class HomeRouterActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val rescue = !StartGuard.ready && StartGuard.attemptAndShouldRescue(this)
        val target = if (rescue) EmergencyHomeActivity::class.java else MainActivity::class.java
        val i = Intent(this, target).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_HOME)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        startActivity(i)
        finish()
        overridePendingTransition(0, 0)
    }
}
