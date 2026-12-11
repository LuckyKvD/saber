package com.adilhanney.saber

import android.app.Activity
import android.content.Intent
import android.content.pm.LauncherApps
import android.graphics.Color
import android.os.Bundle
import android.os.UserManager
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView

/**
 * Notfall-Startbildschirm: einfache App-Liste ohne Flutter, ohne Tresor, ohne Dashboard.
 * Erscheint, wenn Feder als Startbildschirm mehrmals hintereinander beim Start abgestürzt ist.
 */
class EmergencyHomeActivity : Activity() {
    private data class Entry(val label: String, val pkg: String, val cls: String, val serial: Long)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(32, 32, 32, 32)
            setBackgroundColor(Color.WHITE)
            fitsSystemWindows = true
        }
        root.addView(TextView(this).apply {
            text = "Notfall-Startbildschirm\nFeder ist beim Start mehrmals abgestürzt. Hier sind deine Apps."
            setTextColor(Color.BLACK)
            textSize = 18f
        })
        val change = Button(this).apply {
            text = "Startbildschirm wechseln"
            setOnClickListener { startActivity(Intent(Settings.ACTION_HOME_SETTINGS)) }
        }
        val retry = Button(this).apply {
            text = "Feder trotzdem starten"
            setOnClickListener {
                StartGuard.markReady(this@EmergencyHomeActivity)
                startActivity(Intent(this@EmergencyHomeActivity, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                finish()
            }
        }
        root.addView(change)
        root.addView(retry)

        val la = getSystemService(LauncherApps::class.java)
        val um = getSystemService(UserManager::class.java)
        val entries = ArrayList<Entry>()
        for (u in um.userProfiles) {
            val serial = um.getSerialNumberForUser(u)
            for (i in la.getActivityList(null, u)) {
                entries.add(Entry(i.label.toString(), i.componentName.packageName, i.componentName.className, serial))
            }
        }
        entries.sortBy { it.label.lowercase() }
        val list = ListView(this)
        list.adapter = object : ArrayAdapter<Entry>(this, android.R.layout.simple_list_item_1, entries) {
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val v = super.getView(position, convertView, parent) as TextView
                v.text = getItem(position)!!.label
                v.setTextColor(Color.BLACK)
                v.gravity = Gravity.CENTER_VERTICAL
                v.minHeight = 144
                return v
            }
        }
        list.setOnItemClickListener { _, _, pos, _ ->
            val e = entries[pos]
            try {
                la.startMainActivity(android.content.ComponentName(e.pkg, e.cls), um.getUserForSerialNumber(e.serial) ?: android.os.Process.myUserHandle(), null, null)
            } catch (_: Throwable) {
            }
        }
        root.addView(list, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        setContentView(root)
    }

    // Zurück bleibt auf dem Startbildschirm.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {}
}
