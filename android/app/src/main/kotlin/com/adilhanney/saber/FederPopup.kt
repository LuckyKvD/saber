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

/**
 * Meldefenster, wenn Feder nicht vorn ist oder das Gerät gesperrt ist. Vorn und entsperrt
 * zeigt Feder die Fenster selbst. Inhalte bleiben nur im Arbeitsspeicher.
 */
object FederPopup {
    private const val PREFS = "feder_popup"
    const val EXTRA_MAIL = "feder.mail"

    class Item(val kind: String, val app: String, val title: String, val text: String, val open: android.app.PendingIntent?)

    /** Von der Aktivität gesetzt: Feder ist sichtbar. */
    @Volatile var foreground = false

    /** Aus dem Fenster gewählt: „reply“, „forward“ oder „delete“; Feder holt es beim nächsten Öffnen ab. */
    @Volatile var mailAction: String? = null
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
        synchronized(queue) {
            while (queue.size >= 5) queue.removeAt(0)
            queue.add(Item(kind, app, title, text, sbn.notification.contentIntent))
        }
        if (kind == "mail") mailShown = true
        if (kind == "birthday") birthdayShown = java.time.LocalDate.now().toString()
        try {
            ctx.startActivity(Intent(ctx, FederPopupActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Throwable) {
        }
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

    private fun next() {
        synchronized(FederPopup.queue) { if (FederPopup.queue.isNotEmpty()) FederPopup.queue.removeAt(0) }
        render()
    }

    private fun render() {
        val item: FederPopup.Item
        val more: Int
        synchronized(FederPopup.queue) {
            val first = FederPopup.queue.firstOrNull()
            if (first == null) {
                finish()
                return
            }
            item = first
            more = FederPopup.queue.size - 1
        }
        val hidden = FederPopup.locked(this) && !FederPopup.lockContent(this)
        val pad = PhoneUi.dp(this, 20)
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
            background = GradientDrawable().apply {
                setColor(Color.rgb(28, 36, 46))
                cornerRadius = PhoneUi.dp(this@FederPopupActivity, 20).toFloat()
                setStroke(PhoneUi.dp(this@FederPopupActivity, 1), Color.rgb(90, 110, 130))
            }
        }
        fun line(t: String, size: Float, color: Int, bold: Boolean = false, max: Int = 10) {
            card.addView(
                TextView(this).apply {
                    text = t
                    textSize = size
                    setTextColor(color)
                    maxLines = max
                    if (bold) setTypeface(typeface, Typeface.BOLD)
                    setPadding(0, 0, 0, PhoneUi.dp(this@FederPopupActivity, 8))
                },
            )
        }
        line(if (hidden) FederPopup.neutral(item.kind) else item.title, 20f, Color.WHITE, true, 3)
        line(if (item.kind == "apps") item.app else "Feder", 14f, PhoneUi.textSoft)
        if (!hidden && item.text.isNotBlank()) line(item.text, 16f, Color.rgb(220, 226, 232))
        if (hidden) line("Inhalt erst nach dem Entsperren.", 14f, PhoneUi.textSoft)
        if (more > 0) line("und $more weitere", 14f, PhoneUi.textSoft)
        fun button(label: String, action: () -> Unit) {
            card.addView(
                Button(this).apply {
                    text = label
                    setOnClickListener { action() }
                },
                LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT),
            )
        }
        if (item.kind != "birthday") button("Öffnen") { unlocked { open(item, null) } }
        if (item.kind == "mail") {
            button("Antworten") { unlocked { open(item, "reply") } }
            button("Weiterleiten") { unlocked { open(item, "forward") } }
            button("Löschen") { unlocked { open(item, "delete") } }
        }
        button(if (item.kind == "birthday") "Schön!" else "Später") { next() }
        val width = (resources.displayMetrics.widthPixels * 0.86f).toInt().coerceAtMost(PhoneUi.dp(this, 420))
        val scroll = ScrollView(this).apply { addView(card) }
        if (item.kind == "birthday") {
            // Konfetti über den ganzen Bildschirm, das Fenster liegt darunter in der Mitte.
            window.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            setContentView(
                FrameLayout(this).apply {
                    addView(scroll, FrameLayout.LayoutParams(width, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER))
                    addView(ConfettiView(this@FederPopupActivity), FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
                },
                ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT),
            )
        } else {
            window.setLayout(width, ViewGroup.LayoutParams.WRAP_CONTENT)
            setContentView(scroll, ViewGroup.LayoutParams(width, ViewGroup.LayoutParams.WRAP_CONTENT))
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
        synchronized(FederPopup.queue) { FederPopup.queue.clear() }
        try {
            if (mail != null) {
                FederPopup.mailAction = mail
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
