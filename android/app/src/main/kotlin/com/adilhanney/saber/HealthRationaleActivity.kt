package com.adilhanney.saber

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/** Erklärung zur Health-Connect-Berechtigung (verlangt von Health Connect): was Feder liest und was nicht. */
class HealthRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pad = (20 * resources.displayMetrics.density).toInt()
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }
        box.addView(TextView(this).apply {
            textSize = 16f
            text = "Feder liest aus Health Connect nur Schritte, Blutdruck, Puls und Blutsauerstoff, um sie in den Widgets anzuzeigen. " +
                "Die Zahlen bleiben auf diesem Gerät, werden nicht ins Netz gesendet und nicht an Dritte weitergegeben. " +
                "Du kannst den Zugriff jederzeit in den Health-Connect-Einstellungen entziehen."
        })
        box.addView(Button(this).apply {
            text = "OK"
            setOnClickListener { finish() }
        }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).also { it.gravity = Gravity.END })
        setContentView(box)
    }
}
