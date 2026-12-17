package com.adilhanney.saber

import android.app.Activity
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.telecom.Call
import android.telecom.CallAudioState
import android.telecom.PhoneAccountHandle
import android.telecom.TelecomManager
import android.telecom.VideoProfile
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Feders Anrufbildschirm, bewusst ohne Flutter: sofort da, auch wenn Feder nicht läuft, und
 * ein Absturz der App reißt das Gespräch nicht mit. Läuft im Prozess ":call".
 */
class InCallActivity : Activity() {
    private lateinit var tvState: TextView
    private lateinit var tvName: TextView
    private lateinit var tvNumber: TextView
    private lateinit var tvSim: TextView
    private lateinit var tvMore: TextView
    private lateinit var controls: LinearLayout

    private val handler = Handler(Looper.getMainLooper())
    private val onChange: () -> Unit = { render() }
    private val tick = object : Runnable {
        override fun run() {
            render()
            handler.postDelayed(this, 1000)
        }
    }
    private var signature = ""

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(Color.rgb(16, 20, 24))
            setPadding(dp(20), dp(24), dp(20), dp(24))
            fitsSystemWindows = true
        }
        root.addView(spacer())
        tvState = text(18f, Color.rgb(160, 170, 180), false)
        tvName = text(34f, Color.WHITE, true)
        tvNumber = text(20f, Color.rgb(200, 205, 210), false)
        tvSim = text(16f, Color.rgb(160, 170, 180), false)
        tvMore = text(16f, Color.rgb(240, 190, 90), false)
        for (v in listOf(tvState, tvName, tvNumber, tvSim, tvMore)) root.addView(v)
        root.addView(spacer())
        controls = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        }
        root.addView(controls)
        setContentView(root)
        render()
    }

    private fun spacer() = View(this).apply {
        layoutParams = LinearLayout.LayoutParams(0, 0, 1f).also {
            it.width = ViewGroup.LayoutParams.MATCH_PARENT
        }
    }

    private fun text(size: Float, color: Int, bold: Boolean) = TextView(this).apply {
        textSize = size
        setTextColor(color)
        gravity = Gravity.CENTER
        if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).also {
            it.topMargin = dp(6)
        }
    }

    override fun onStart() {
        super.onStart()
        PhoneCalls.listen(onChange)
        handler.post(tick)
    }

    override fun onStop() {
        PhoneCalls.unlisten(onChange)
        handler.removeCallbacks(tick)
        super.onStop()
    }

    private fun row() = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    private fun button(label: String, color: Int, onClick: () -> Unit) = Button(this).apply {
        text = label
        isAllCaps = false
        textSize = 18f
        setTextColor(Color.WHITE)
        minHeight = dp(72)
        minimumHeight = dp(72)
        background = GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(16).toFloat()
        }
        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).also {
            it.setMargins(dp(6), dp(6), dp(6), dp(6))
        }
        setOnClickListener { onClick() }
    }

    private val grey = Color.rgb(60, 68, 76)
    private val blue = Color.rgb(30, 100, 190)
    private val green = Color.rgb(30, 150, 70)
    private val red = Color.rgb(200, 45, 45)

    private fun accounts(): List<PhoneAccountHandle> = try {
        getSystemService(TelecomManager::class.java).callCapablePhoneAccounts
    } catch (_: Throwable) {
        emptyList()
    }

    private fun accountLabel(h: PhoneAccountHandle): String = try {
        getSystemService(TelecomManager::class.java).getPhoneAccount(h)?.label?.toString() ?: "SIM"
    } catch (_: Throwable) {
        "SIM"
    }

    private fun render() {
        val call = PhoneCalls.primary()
        if (call == null) {
            finish()
            return
        }
        val st = PhoneCalls.stateOf(call)
        val audio = PhoneCalls.audio()
        tvState.text = (PhoneCalls.stateText(call) + "  " + PhoneCalls.duration(call)).trim()
        tvName.text = PhoneCalls.displayName(this, call)
        val num = PhoneCalls.number(call)
        tvNumber.text = if (num != null && num != tvName.text.toString()) num else ""
        tvNumber.visibility = if (tvNumber.text.isEmpty()) View.GONE else View.VISIBLE
        tvSim.text = PhoneCalls.simLabel(this, call)?.let { "SIM: $it" } ?: ""
        tvSim.visibility = if (tvSim.text.isEmpty()) View.GONE else View.VISIBLE
        val others = PhoneCalls.calls.size - 1
        tvMore.text = if (others > 0) "Weitere Anrufe: $others" else ""
        tvMore.visibility = if (others > 0) View.VISIBLE else View.GONE

        val sig = "$st|${audio?.isMuted}|${audio?.route}|${audio?.supportedRouteMask}|${PhoneCalls.calls.size}|${call.details?.callCapabilities}"
        if (sig == signature) return
        signature = sig
        buildControls(call, st, audio)
    }

    private fun buildControls(call: Call, st: Int, audio: CallAudioState?) {
        controls.removeAllViews()
        when (st) {
            Call.STATE_RINGING -> {
                val r = row()
                r.addView(button("Ablehnen", red) { safe { call.reject(false, null) } })
                r.addView(button("Annehmen", green) { safe { call.answer(VideoProfile.STATE_AUDIO_ONLY) } })
                controls.addView(r)
            }
            Call.STATE_SELECT_PHONE_ACCOUNT -> {
                for (h in accounts()) {
                    val r = row()
                    r.addView(button("Mit " + accountLabel(h) + " anrufen", blue) { safe { call.phoneAccountSelected(h, false) } })
                    controls.addView(r)
                }
                val r = row()
                r.addView(button("Abbrechen", red) { safe { call.disconnect() } })
                controls.addView(r)
            }
            else -> {
                val a = row()
                val muted = audio?.isMuted == true
                a.addView(button(if (muted) "Stumm: an" else "Stumm", if (muted) blue else grey) {
                    safe { PhoneCalls.service?.setMuted(!muted) }
                })
                val d = call.details
                if (d != null && (d.can(Call.Details.CAPABILITY_HOLD) || d.can(Call.Details.CAPABILITY_SUPPORT_HOLD))) {
                    val held = st == Call.STATE_HOLDING
                    a.addView(button(if (held) "Fortsetzen" else "Halten", if (held) blue else grey) {
                        safe { if (held) call.unhold() else call.hold() }
                    })
                }
                controls.addView(a)
                routeRow(audio)?.let { controls.addView(it) }
                val e = row()
                e.addView(button("Auflegen", red) { safe { call.disconnect() } })
                controls.addView(e)
            }
        }
    }

    /** Audio-Wege (Hörer, Lautsprecher, Bluetooth, Kabel-Headset): nur die, die das Telefon gerade anbietet. */
    private fun routeRow(audio: CallAudioState?): LinearLayout? {
        if (audio == null) return null
        val mask = audio.supportedRouteMask
        val routes = listOf(
            CallAudioState.ROUTE_EARPIECE to "Hörer",
            CallAudioState.ROUTE_SPEAKER to "Lautsprecher",
            CallAudioState.ROUTE_BLUETOOTH to "Bluetooth",
            CallAudioState.ROUTE_WIRED_HEADSET to "Headset",
        ).filter { (mask and it.first) != 0 }
        if (routes.size < 2) return null
        val r = row()
        for ((route, label) in routes) {
            r.addView(button(label, if (audio.route == route) blue else grey) {
                @Suppress("DEPRECATION")
                safe { PhoneCalls.service?.setAudioRoute(route) }
            })
        }
        return r
    }

    private inline fun safe(block: () -> Unit) {
        try {
            block()
        } catch (_: Throwable) {
        }
    }
}
