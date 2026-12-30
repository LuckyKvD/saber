package com.adilhanney.saber

import android.app.Activity
import android.app.ActivityOptions
import android.app.KeyguardManager
import android.app.Notification
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.service.notification.StatusBarNotification
import android.view.Gravity
import android.view.ViewGroup
import android.view.Window
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.io.File
import org.json.JSONArray

/**
 * Meldefenster, wenn Feder nicht vorn ist oder das Gerät gesperrt ist. Vorn und entsperrt
 * zeigt Feder die Fenster selbst. Inhalte bleiben nur im Arbeitsspeicher.
 */
object FederPopup {
    private const val PREFS = "feder_popup"
    const val EXTRA_MAIL = "feder.mail"

    private const val MAX = 200
    private const val MAILS = "popup_mails.json"

    class Item(
        val kind: String,
        val app: String,
        val title: String,
        val text: String,
        val open: android.app.PendingIntent?,
        /** Bei Feder-Mails: Konto, Ordner und Nummer, damit die richtige Mail getroffen wird. */
        val mail: String? = null,
    )

    /** Von der Aktivität gesetzt: Feder ist sichtbar. */
    @Volatile var foreground = false

    /** Aus dem Fenster gewählt: „reply“, „forward“ oder „delete“; Feder holt es beim nächsten Öffnen ab. */
    @Volatile var mailAction: String? = null
    @Volatile var mailKey: String? = null
    @Volatile var mailShown = false
    /** Tag, an dem das Geburtstagsfenster im Hintergrund gezeigt wurde. */
    @Volatile var birthdayShown: String? = null

    val queue = ArrayList<Item>()

    fun configure(ctx: Context, kinds: List<String>, apps: List<String>, lockContent: Boolean) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putStringSet("kinds", kinds.toSet())
            .putStringSet("apps", apps.toSet())
            .putBoolean("lockContent", lockContent)
            .apply()
    }

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun apps(ctx: Context): Set<String> = prefs(ctx).getStringSet("apps", emptySet()) ?: emptySet()

    fun lockContent(ctx: Context) = prefs(ctx).getBoolean("lockContent", false)

    fun locked(ctx: Context) = ctx.getSystemService(KeyguardManager::class.java).isKeyguardLocked

    /** Die Art einer Meldung; `null` = nie ein Fenster. */
    fun kindOf(ctx: Context, sbn: StatusBarNotification): String? {
        if (sbn.packageName != ctx.packageName) return if (apps(ctx).contains(sbn.packageName)) "apps" else null
        val n = sbn.notification
        val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) n.channelId else null
        return when (channel) {
            "feder_mail" -> "mail"
            "feder_news" -> "news"
            "feder_wetter" -> "weather"
            "feder_geburtstag" -> "birthday"
            "feder_wochenplan" -> "week"
            "feder_verbrauch" -> "usage"
            "feder_befinden_dringend" -> "mood"
            "feder_termine" -> when (n.category) {
                Notification.CATEGORY_EVENT -> "event"
                Notification.CATEGORY_REMINDER -> "task"
                else -> null
            }
            else -> null
        }
    }

    fun offer(ctx: Context, sbn: StatusBarNotification, title: String, text: String) {
        val kind = kindOf(ctx, sbn) ?: return
        if (!(prefs(ctx).getStringSet("kinds", emptySet()) ?: emptySet()).contains(kind)) return
        val locked = locked(ctx)
        if (foreground && !locked) return
        // Am Standort zeigt die Wetterwarnung über anderen Apps schon ein eigenes Fenster.
        if (kind == "weather" && !locked) return
        if (WeatherAlertReceiver.doNotDisturb(ctx) || !Settings.canDrawOverlays(ctx)) return
        val app = try {
            val pm = ctx.packageManager
            pm.getApplicationLabel(pm.getApplicationInfo(sbn.packageName, 0)).toString()
        } catch (_: Throwable) {
            sbn.packageName
        }
        val open = sbn.notification.contentIntent
        val mails = if (kind == "mail") takeMails(ctx, open) else emptyList()
        synchronized(queue) {
            if (mails.isNotEmpty()) {
                for (m in mails) {
                    queue.removeAll { it.mail == m.mail }
                    queue.add(m)
                }
            } else if (queue.none { it.kind == kind && it.app == app && it.title == title && it.text == text }) {
                queue.add(Item(kind, app, title, text, open))
            }
            while (queue.size > MAX) queue.removeAt(0)
        }
        if (kind == "mail") mailShown = true
        if (kind == "birthday") birthdayShown = java.time.LocalDate.now().toString()
        try {
            ctx.startActivity(Intent(ctx, FederPopupActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Throwable) {
        }
    }

    /** Die von Feder hinterlegten neuen Mails; die Datei wird dabei geleert. */
    private fun takeMails(ctx: Context, open: android.app.PendingIntent?): List<Item> = try {
        val file = File(ctx.noBackupFilesDir, MAILS)
        if (!file.exists()) {
            emptyList()
        } else {
            val list = JSONArray(file.readText())
            file.delete()
            (0 until list.length()).map {
                val o = list.getJSONObject(it)
                Item("mail", "Feder", o.optString("from"), o.optString("subject"), open, o.getString("key"))
            }
        }
    } catch (_: Throwable) {
        emptyList()
    }

    /** „Später“: Wecker, der auch im Ruhezustand kommt. */
    fun remindLater(ctx: Context, delayMs: Long) {
        val intent = android.app.PendingIntent.getBroadcast(
            ctx, 0, Intent(ctx, FederLaterReceiver::class.java),
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE,
        )
        ctx.getSystemService(android.app.AlarmManager::class.java)
            .setAndAllowWhileIdle(android.app.AlarmManager.ELAPSED_REALTIME_WAKEUP, android.os.SystemClock.elapsedRealtime() + delayMs, intent)
    }

    fun showAgain(ctx: Context) {
        if (foreground && !locked(ctx)) return
        // Ist die Mail-Meldung oben weg, sind die Mails erledigt.
        val mailOpen = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            ctx.getSystemService(android.app.NotificationManager::class.java).activeNotifications.any { it.notification.channelId == "feder_mail" }
        val rest = synchronized(queue) {
            if (!mailOpen) queue.removeAll { it.kind == "mail" }
            queue.size
        }
        if (rest == 0 || WeatherAlertReceiver.doNotDisturb(ctx) || !Settings.canDrawOverlays(ctx)) return
        try {
            ctx.startActivity(Intent(ctx, FederPopupActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Throwable) {
        }
    }

    /** „Löschen“ im Fenster: Feder führt es beim nächsten Öffnen aus. */
    fun deleteLater(ctx: Context, key: String) {
        val all = HashSet(prefs(ctx).getStringSet("deletes", emptySet()) ?: emptySet())
        all.add(key)
        prefs(ctx).edit().putStringSet("deletes", all).apply()
    }

    fun takeDeletes(ctx: Context): List<String> {
        val all = prefs(ctx).getStringSet("deletes", emptySet())?.toList() ?: emptyList()
        if (all.isNotEmpty()) prefs(ctx).edit().remove("deletes").apply()
        return all
    }

    /** Was auf dem gesperrten Bildschirm ohne Freigabe steht. */
    fun neutral(kind: String) = when (kind) {
        "mail" -> "Neue E-Mail"
        "event" -> "Termin"
        "task" -> "Aufgabe fällig"
        "news" -> "Neue Artikel"
        "weather" -> "Wetterwarnung"
        "birthday" -> "Geburtstag"
        "week" -> "Wochenplan"
        "usage" -> "Zählerstände"
        "mood" -> "Befinden"
        else -> "Neue Nachricht"
    }
}

class FederPopupActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestWindowFeature(Window.FEATURE_NO_TITLE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) setShowWhenLocked(true)
        window.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        setFinishOnTouchOutside(false)
        render()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        render()
    }

    override fun onResume() {
        super.onResume()
        render()
    }

    private fun remove(item: FederPopup.Item) {
        synchronized(FederPopup.queue) { FederPopup.queue.remove(item) }
        render()
    }

    private fun later(minutes: Long) {
        FederPopup.remindLater(applicationContext, minutes * 60_000L)
        finish()
    }

    private fun chooseLater() {
        val theme = android.R.style.Theme_Material_Dialog_Alert
        val choices = arrayOf("In 30 Minuten", "In 60 Minuten", "In 100 Minuten", "Eigene Minuten …", "Um eine Uhrzeit …")
        android.app.AlertDialog.Builder(this, theme)
            .setTitle("Wann noch einmal?")
            .setItems(choices) { _, which ->
                when (which) {
                    0 -> later(30)
                    1 -> later(60)
                    2 -> later(100)
                    3 -> {
                        val field = android.widget.EditText(this)
                        field.inputType = android.text.InputType.TYPE_CLASS_NUMBER
                        field.setTextColor(Color.WHITE)
                        android.app.AlertDialog.Builder(this, theme)
                            .setTitle("In wie vielen Minuten?")
                            .setView(field)
                            .setPositiveButton("OK") { _, _ ->
                                val m = field.text.toString().toLongOrNull()
                                if (m != null && m in 1..1440) later(m)
                            }
                            .setNegativeButton("Abbrechen", null)
                            .show()
                    }
                    else -> {
                        val now = java.time.LocalTime.now()
                        android.app.TimePickerDialog(this, theme, { _, h, m ->
                            var diff = (h * 60 + m) - (now.hour * 60 + now.minute)
                            if (diff <= 0) diff += 1440
                            later(diff.toLong())
                        }, now.hour, now.minute, true).show()
                    }
                }
            }
            .setNegativeButton("Abbrechen", null)
            .show()
    }

    private fun clearAll() {
        synchronized(FederPopup.queue) { FederPopup.queue.clear() }
        finish()
    }

    private fun render() {
        val items = synchronized(FederPopup.queue) { FederPopup.queue.toList().asReversed() }
        if (items.isEmpty()) {
            finish()
            return
        }
        val hidden = FederPopup.locked(this) && !FederPopup.lockContent(this)
        val pad = PhoneUi.dp(this, 18)
        fun box(color: Int, radius: Int) = GradientDrawable().apply {
            setColor(color)
            cornerRadius = PhoneUi.dp(this@FederPopupActivity, radius).toFloat()
        }
        fun label(t: String, size: Float, color: Int, bold: Boolean = false, max: Int = 4) = TextView(this).apply {
            text = t
            textSize = size
            setTextColor(color)
            maxLines = max
            if (bold) setTypeface(typeface, Typeface.BOLD)
            setPadding(0, 0, 0, PhoneUi.dp(this@FederPopupActivity, 4))
        }
        fun button(row: LinearLayout, title: String, action: () -> Unit) {
            row.addView(
                Button(this).apply {
                    text = title
                    textSize = 13f
                    minWidth = 0
                    minimumWidth = 0
                    setOnClickListener { action() }
                },
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f),
            )
        }
        fun buttons() = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }

        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        for ((group, rows) in items.groupBy { if (it.kind == "apps") it.app else FederPopup.neutral(it.kind) }) {
            list.addView(label("$group · ${rows.size}", 15f, PhoneUi.textSoft, true))
            // Gesperrt ohne Freigabe: nur die Anzahl je Art.
            if (hidden) continue
            for (item in rows) {
                val entry = LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    background = box(Color.rgb(40, 50, 62), 12)
                    val p = PhoneUi.dp(this@FederPopupActivity, 10)
                    setPadding(p, p, p, p)
                }
                entry.addView(label(item.title.ifBlank { FederPopup.neutral(item.kind) }, 16f, Color.WHITE, true, 2))
                if (item.text.isNotBlank()) entry.addView(label(item.text, 14f, Color.rgb(220, 226, 232)))
                val first = buttons()
                if (item.kind != "birthday") button(first, "Öffnen") { unlocked { open(item, null) } }
                // Löschen nur, wenn man sieht, welche Mail gemeint ist.
                if (item.mail != null) {
                    button(first, "Antworten") { unlocked { open(item, "reply") } }
                    entry.addView(first)
                    val second = buttons()
                    button(second, "Weiterleiten") { unlocked { open(item, "forward") } }
                    if (item.title.isNotBlank() || item.text.isNotBlank()) {
                        button(second, "Löschen") {
                            unlocked {
                                FederPopup.deleteLater(this, item.mail)
                                remove(item)
                            }
                        }
                    }
                    button(second, "✕") { remove(item) }
                    entry.addView(second)
                } else {
                    button(first, "✕") { remove(item) }
                    entry.addView(first)
                }
                list.addView(
                    entry,
                    LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = PhoneUi.dp(this@FederPopupActivity, 8)
                    },
                )
            }
        }

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
            background = box(Color.rgb(28, 36, 46), 20).apply { setStroke(PhoneUi.dp(this@FederPopupActivity, 1), Color.rgb(90, 110, 130)) }
        }
        card.addView(label(if (items.size == 1) "1 Meldung" else "${items.size} Meldungen", 20f, Color.WHITE, true))
        if (hidden) card.addView(label("Inhalt erst nach dem Entsperren.", 14f, PhoneUi.textSoft))
        card.addView(ScrollView(this).apply { addView(list) }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        if (hidden) {
            val unlock = buttons()
            button(unlock, "Entsperren und anzeigen") { unlocked { render() } }
            card.addView(unlock)
        }
        val bottom = buttons()
        button(bottom, "Alle wegdrücken") { clearAll() }
        button(bottom, "Später") {
            chooseLater()
        }
        card.addView(bottom)

        val metrics = resources.displayMetrics
        val width = (metrics.widthPixels * 0.9f).toInt().coerceAtMost(PhoneUi.dp(this, 460))
        // Lange Stapel füllen höchstens den Großteil des Bildschirms und werden dort geblättert.
        val count = if (hidden) 0 else items.size
        val height = if (count > 2) (metrics.heightPixels * 0.8f).toInt() else ViewGroup.LayoutParams.WRAP_CONTENT
        if (height == ViewGroup.LayoutParams.WRAP_CONTENT) {
            (card.getChildAt(if (hidden) 2 else 1).layoutParams as LinearLayout.LayoutParams).apply {
                this.height = ViewGroup.LayoutParams.WRAP_CONTENT
                weight = 0f
            }
        }
        if (items.any { it.kind == "birthday" }) {
            // Konfetti über den ganzen Bildschirm, das Fenster liegt darunter in der Mitte.
            window.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            setContentView(
                FrameLayout(this).apply {
                    addView(card, FrameLayout.LayoutParams(width, height, Gravity.CENTER))
                    addView(ConfettiView(this@FederPopupActivity), FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
                },
                ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT),
            )
        } else {
            window.setLayout(width, height)
            setContentView(card, ViewGroup.LayoutParams(width, height))
        }
    }

    private fun unlocked(then: () -> Unit) {
        val km = getSystemService(KeyguardManager::class.java)
        if (!km.isKeyguardLocked || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            then()
            return
        }
        km.requestDismissKeyguard(
            this,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = then()
            },
        )
    }

    private fun open(item: FederPopup.Item, mail: String?) {
        // Nur dieser Eintrag verschwindet, der Rest des Stapels bleibt.
        synchronized(FederPopup.queue) { FederPopup.queue.remove(item) }
        try {
            if (mail != null) {
                FederPopup.mailAction = mail
                FederPopup.mailKey = item.mail
                startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } else if (Build.VERSION.SDK_INT >= 34) {
                val options = ActivityOptions.makeBasic()
                    .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
                item.open?.send(this, 0, null, null, null, null, options.toBundle())
            } else {
                item.open?.send()
            }
        } catch (_: Throwable) {
        }
        finish()
    }
}

/** Weckt das Meldefenster nach „Später“. */
class FederLaterReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = FederPopup.showAgain(context)
}
