package com.adilhanney.saber

import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.telecom.Call
import android.telecom.CallAudioState
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs

/**
 * Schmale Anruf-Leiste über allen Apps (auch über Feder), solange ein Gespräch läuft und der
 * große Anrufbildschirm nicht vorn steht. Braucht die Freigabe „Über anderen Apps einblenden“.
 * Läuft wie der Rest im Prozess ":call". Ziehen verschiebt die Leiste, Tippen öffnet den Bildschirm.
 */
object MiniBar {
    private var root: View? = null
    private var params: WindowManager.LayoutParams? = null
    private var tvName: TextView? = null
    private var tvInfo: TextView? = null
    private var muteCircle: FrameLayout? = null
    private var speakerCircle: FrameLayout? = null
    private var swapCircle: FrameLayout? = null
    private var lastName = ""
    private var avatarHolder: FrameLayout? = null
    private var appContext: Context? = null
    private var savedY = -1
    private val handler = Handler(Looper.getMainLooper())
    private val tick = object : Runnable {
        override fun run() {
            appContext?.let { update(it) }
            if (root != null) handler.postDelayed(this, 1000)
        }
    }

    fun canDraw(ctx: Context): Boolean = try {
        Settings.canDrawOverlays(ctx)
    } catch (_: Throwable) {
        false
    }

    fun update(ctx: Context) {
        val call = PhoneCalls.primary()
        if (call == null || PhoneCalls.stateOf(call) == Call.STATE_RINGING || InCallActivity.visible || !canDraw(ctx)) {
            remove(ctx)
            return
        }
        appContext = ctx.applicationContext
        if (root == null) {
            // Figur zuerst, damit die Leiste darüber liegt.
            PhoneFigureOverlay.show(ctx)
            if (!create(ctx)) {
                PhoneFigureOverlay.hide(ctx)
                return
            }
        }
        refresh(ctx, call)
        PhoneFigureOverlay.update(call)
    }

    fun remove(ctx: Context) {
        handler.removeCallbacks(tick)
        PhoneFigureOverlay.hide(ctx)
        val v = root ?: return
        try {
            ctx.getSystemService(WindowManager::class.java).removeView(v)
        } catch (_: Throwable) {
        }
        root = null
        params = null
        tvName = null
        tvInfo = null
        muteCircle = null
        speakerCircle = null
        swapCircle = null
        avatarHolder = null
        lastName = ""
    }

    private fun create(ctx: Context): Boolean {
        val app = ctx.applicationContext
        val wm = app.getSystemService(WindowManager::class.java)
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        )
        lp.gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        lp.y = if (savedY >= 0) savedY else PhoneUi.dp(app, 40)

        val bar = LinearLayout(app).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(PhoneUi.dp(app, 10), PhoneUi.dp(app, 8), PhoneUi.dp(app, 10), PhoneUi.dp(app, 8))
            background = android.graphics.drawable.GradientDrawable().apply {
                setColor(Color.argb(245, 24, 30, 36))
                cornerRadius = PhoneUi.dp(app, 32).toFloat()
            }
            elevation = PhoneUi.dp(app, 8).toFloat()
        }
        val holder = FrameLayout(app).apply {
            layoutParams = LinearLayout.LayoutParams(PhoneUi.dp(app, 44), PhoneUi.dp(app, 44))
        }
        val texts = LinearLayout(app).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).also {
                it.leftMargin = PhoneUi.dp(app, 10)
                it.rightMargin = PhoneUi.dp(app, 6)
            }
        }
        val name = TextView(app).apply {
            textSize = 16f
            setTextColor(Color.WHITE)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        val info = TextView(app).apply {
            textSize = 13f
            setTextColor(PhoneUi.textSoft)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        texts.addView(name)
        texts.addView(info)

        val mute = PhoneUi.iconCircle(app, R.drawable.ic_phone_mic, PhoneUi.grey, 44, 22)
        val speaker = PhoneUi.iconCircle(app, R.drawable.ic_phone_volume_up, PhoneUi.grey, 44, 22)
        val hangup = PhoneUi.iconCircle(app, R.drawable.ic_phone_call_end, PhoneUi.red, 44, 22)
        // Nur sichtbar, solange ein zweiter Anruf da ist: wechselt zwischen den Gesprächen (halten und fortsetzen).
        val swap = PhoneUi.iconCircle(app, R.drawable.ic_phone_play, PhoneUi.blue, 44, 22).apply { visibility = View.GONE }
        swap.setOnClickListener {
            try {
                val cur = PhoneCalls.primary()
                val other = PhoneCalls.top().firstOrNull { it !== cur && PhoneCalls.stateOf(it) != Call.STATE_DISCONNECTED && PhoneCalls.stateOf(it) != Call.STATE_DISCONNECTING }
                if (cur != null && other != null) {
                    if (PhoneCalls.stateOf(cur) == Call.STATE_ACTIVE) cur.hold()
                    if (PhoneCalls.stateOf(other) == Call.STATE_HOLDING) other.unhold()
                }
            } catch (_: Throwable) {
            }
        }
        // Notiz zum Gespräch: Feder öffnet eine neue Notiz, die mit dem Anruf verbunden ist.
        val note = PhoneUi.iconCircle(app, R.drawable.ic_phone_note, PhoneUi.grey, 44, 22)
        note.setOnClickListener {
            try {
                app.startActivity(
                    android.content.Intent(app, MainActivity::class.java).apply {
                        action = QuickNoteWidget.ACTION_CALL_NOTE
                        flags = android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP
                    },
                )
            } catch (_: Throwable) {
            }
        }
        for (c in listOf(swap, note, mute, speaker, hangup)) {
            (c.layoutParams as LinearLayout.LayoutParams).leftMargin = PhoneUi.dp(app, 6)
        }
        mute.setOnClickListener {
            try {
                PhoneCalls.service?.setMuted(PhoneCalls.audio()?.isMuted != true)
            } catch (_: Throwable) {
            }
        }
        speaker.setOnClickListener { PhoneCalls.toggleSpeaker() }
        hangup.setOnClickListener {
            try {
                PhoneCalls.primary()?.disconnect()
            } catch (_: Throwable) {
            }
        }

        // Ziehen am Namen verschiebt die Leiste, kurzes Tippen öffnet den Anrufbildschirm.
        var downY = 0f
        var startY = 0
        var moved = false
        val drag = View.OnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    downY = e.rawY
                    startY = lp.y
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dy = e.rawY - downY
                    if (abs(dy) > PhoneUi.dp(app, 6)) moved = true
                    if (moved) {
                        lp.y = (startY + dy).toInt().coerceAtLeast(0)
                        savedY = lp.y
                        try {
                            wm.updateViewLayout(root, lp)
                        } catch (_: Throwable) {
                        }
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) PhoneCalls.openUi(app)
                    true
                }
                else -> false
            }
        }
        texts.setOnTouchListener(drag)
        holder.setOnTouchListener(drag)

        bar.addView(holder)
        bar.addView(texts)
        bar.addView(swap)
        bar.addView(note)
        bar.addView(mute)
        bar.addView(speaker)
        bar.addView(hangup)

        val outer = FrameLayout(app).apply {
            setPadding(PhoneUi.dp(app, 10), 0, PhoneUi.dp(app, 10), 0)
            addView(bar)
        }
        try {
            wm.addView(outer, lp)
        } catch (_: Throwable) {
            return false
        }
        root = outer
        params = lp
        tvName = name
        tvInfo = info
        muteCircle = mute
        speakerCircle = speaker
        swapCircle = swap
        avatarHolder = holder
        handler.postDelayed(tick, 1000)
        return true
    }

    private fun refresh(ctx: Context, call: Call) {
        val name = PhoneCalls.displayName(ctx, call)
        val photo = PhoneCalls.number(call)?.let { PhoneCalls.photo(ctx, it) }
        val avatarKey = name + (if (photo != null) "#foto" else "")
        if (avatarKey != lastName) {
            lastName = avatarKey
            avatarHolder?.let {
                it.removeAllViews()
                it.addView(PhoneUi.avatar(ctx, name, 44, photo))
            }
        }
        tvName?.text = name
        val audio = PhoneCalls.audio()
        val others = PhoneCalls.top().filter {
            it !== call && PhoneCalls.stateOf(it) != Call.STATE_DISCONNECTED && PhoneCalls.stateOf(it) != Call.STATE_DISCONNECTING
        }
        swapCircle?.visibility = if (others.isEmpty()) View.GONE else View.VISIBLE
        var info = (PhoneCalls.stateText(call) + "  " + PhoneCalls.duration(call)).trim()
        if (others.isNotEmpty()) info += " · 2. Anruf: " + PhoneCalls.displayName(ctx, others.first())
        tvInfo?.text = if (audio?.route == CallAudioState.ROUTE_BLUETOOTH) "$info · Bluetooth" else info
        muteCircle?.let {
            val muted = audio?.isMuted == true
            PhoneUi.recolor(it, if (muted) PhoneUi.blue else PhoneUi.grey)
            PhoneUi.setIcon(it, if (muted) R.drawable.ic_phone_mic_off else R.drawable.ic_phone_mic)
        }
        speakerCircle?.let { PhoneUi.recolor(it, if (audio?.route == CallAudioState.ROUTE_SPEAKER) PhoneUi.blue else PhoneUi.grey) }
    }
}
