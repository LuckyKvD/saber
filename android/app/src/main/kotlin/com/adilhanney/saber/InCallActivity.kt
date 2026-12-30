package com.adilhanney.saber

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Color
import android.net.Uri
import android.provider.ContactsContract
import android.text.InputType
import android.widget.EditText
import android.widget.Toast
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
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.content.Intent
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Feders Anrufbildschirm, bewusst ohne Flutter: sofort da, auch wenn Feder nicht läuft, und
 * ein Absturz der App reißt das Gespräch nicht mit. Läuft im Prozess ":call".
 */
class InCallActivity : Activity() {
    companion object {
        /** Wahr, solange der Anrufbildschirm sichtbar ist (dann braucht es keine Mini-Leiste). */
        @Volatile
        var visible = false
        private const val PICK_CONTACT = 4719
    }

    private lateinit var tvState: TextView
    private lateinit var tvName: TextView
    private lateinit var tvNumber: TextView
    private lateinit var tvSim: TextView
    private lateinit var tvBt: TextView
    private lateinit var tvTyped: TextView
    private lateinit var avatarHolder: FrameLayout
    private var figure: PhoneFigureLayer? = null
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
    private var lastName = ""
    private var keypad = false
    private val typed = StringBuilder()

    private fun dp(v: Int) = PhoneUi.dp(this, v)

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
            setPadding(dp(20), dp(24), dp(20), dp(28))
            fitsSystemWindows = true
        }
        root.addView(spacer())
        avatarHolder = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(avatarDp()), dp(avatarDp())).also { it.gravity = Gravity.CENTER_HORIZONTAL }
        }
        root.addView(avatarHolder)
        tvName = text(32f, Color.WHITE, true).also { it.maxLines = 2 }
        tvNumber = text(18f, Color.rgb(200, 205, 210), false)
        tvState = text(18f, PhoneUi.textSoft, false)
        tvSim = text(15f, PhoneUi.textSoft, false)
        tvBt = text(15f, Color.rgb(120, 175, 255), false)
        tvTyped = text(26f, Color.WHITE, false)
        for (v in listOf(tvName, tvNumber, tvState, tvSim, tvBt, tvTyped)) root.addView(v)
        root.addView(spacer())
        controls = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        }
        root.addView(controls)
        // Eigenes Hintergrundbild (Einstellungen): zart über die ganze Fläche, hinter allen Elementen.
        val container = FrameLayout(this).apply { setBackgroundColor(PhoneUi.background) }
        PhoneBackground.load(this)?.let { bmp ->
            container.addView(
                ImageView(this).apply {
                    setImageBitmap(bmp)
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    alpha = PhoneBackground.ALPHA
                },
                FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT),
            )
        }
        container.addView(root, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        // Telefon-Männchen (nur wenn Bilder geladen sind): liegt über allem; antippen verscheucht es kurz.
        figure = PhoneFigureLayer(this, container, top = {
            listOf(tvName, tvNumber, tvState, tvSim, tvBt, tvTyped).filter { it.visibility == View.VISIBLE }.maxOf { it.bottom }
        })
        setContentView(container)
        render()
    }

    /** Bild des Anrufers: groß, aber auf niedrigen Bildschirmen (quer) nur so groß, dass die Knöpfe bleiben. */
    private fun avatarDp() = (resources.configuration.screenHeightDp * 26 / 100).coerceIn(104, 208)

    private fun spacer() = View(this).apply {
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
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
        visible = true
        PhoneCalls.sync()
        handler.post(tick)
    }

    override fun onDestroy() {
        figure?.stop()
        figure = null
        super.onDestroy()
    }

    override fun onStop() {
        PhoneCalls.unlisten(onChange)
        handler.removeCallbacks(tick)
        visible = false
        figure?.update(ringing = false, talking = false)
        PhoneCalls.sync()
        super.onStop()
    }

    private fun row() = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).also {
            it.topMargin = dp(10)
        }
    }

    /** Runder Knopf mit Beschriftung darunter. */
    private fun action(label: String, res: Int, color: Int, sizeDp: Int = 64, onClick: () -> Unit): LinearLayout {
        val circle = PhoneUi.iconCircle(this, res, color, sizeDp, sizeDp * 5 / 11)
        circle.setOnClickListener { onClick() }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            addView(circle)
            addView(
                TextView(this@InCallActivity).apply {
                    text = label
                    textSize = 13f
                    setTextColor(PhoneUi.textSoft)
                    gravity = Gravity.CENTER
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).also {
                        it.topMargin = dp(4)
                    }
                },
            )
        }
    }

    private fun pill(label: String, color: Int, onClick: () -> Unit) = Button(this).apply {
        text = label
        isAllCaps = false
        textSize = 17f
        setTextColor(Color.WHITE)
        minHeight = dp(64)
        minimumHeight = dp(64)
        background = android.graphics.drawable.GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(32).toFloat()
        }
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).also {
            it.setMargins(dp(8), dp(6), dp(8), dp(6))
        }
        setOnClickListener { onClick() }
    }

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

    /** Name des Bluetooth-Geräts (Auto, Headset), wenn der Ton gerade darüber läuft. Leer = unbekannt. */
    private fun bluetoothName(audio: CallAudioState?): String? {
        if (audio == null || audio.route != CallAudioState.ROUTE_BLUETOOTH) return null
        if (Build.VERSION.SDK_INT >= 28) {
            try {
                val n = audio.activeBluetoothDevice?.name
                if (!n.isNullOrBlank()) return n
            } catch (_: Throwable) {
                // ohne Bluetooth-Berechtigung kein Name
            }
        }
        return ""
    }

    private fun render() {
        val call = PhoneCalls.primary()
        if (call == null) {
            dialog?.dismiss()
            finish()
            return
        }
        val st = PhoneCalls.stateOf(call)
        figure?.update(ringing = st == Call.STATE_RINGING, talking = st == Call.STATE_ACTIVE)
        val audio = PhoneCalls.audio()
        val name = PhoneCalls.displayName(this, call)
        val num = PhoneCalls.number(call)
        val photo = num?.let { PhoneCalls.photo(this, it) }
        val avatarKey = name + (if (photo != null) "#foto" else "")
        if (avatarKey != lastName) {
            lastName = avatarKey
            avatarHolder.removeAllViews()
            avatarHolder.addView(PhoneUi.avatar(this, name, avatarDp(), photo))
        }
        tvName.text = name
        tvNumber.text = if (num != null && num != name) num else ""
        tvNumber.visibility = if (tvNumber.text.isEmpty()) View.GONE else View.VISIBLE
        tvState.text = (PhoneCalls.stateText(call) + "  " + PhoneCalls.duration(call)).trim()
        tvSim.text = PhoneCalls.simLabel(this, call)?.let { "SIM: $it" } ?: ""
        tvSim.visibility = if (tvSim.text.isEmpty()) View.GONE else View.VISIBLE
        val bt = bluetoothName(audio)
        tvBt.text = if (bt == null) "" else if (bt.isEmpty()) "Bluetooth" else "Bluetooth: $bt"
        tvBt.visibility = if (bt == null) View.GONE else View.VISIBLE
        tvTyped.text = typed.toString()
        tvTyped.visibility = if (keypad && typed.isNotEmpty()) View.VISIBLE else View.GONE

        val others = PhoneCalls.top().filter {
            it !== call && PhoneCalls.stateOf(it) != Call.STATE_DISCONNECTED && PhoneCalls.stateOf(it) != Call.STATE_DISCONNECTING
        }
        val otherSig = others.joinToString(",") { "${System.identityHashCode(it)}:${PhoneCalls.stateOf(it)}:${PhoneCalls.displayName(this, it)}" }
        val sig = "$st|${audio?.isMuted}|${audio?.route}|${audio?.supportedRouteMask}|$otherSig|${call.details?.callCapabilities}|$keypad"
        if (sig == signature) return
        signature = sig
        buildControls(call, st, audio, others)
    }

    private fun buildControls(call: Call, st: Int, audio: CallAudioState?, others: List<Call>) {
        controls.removeAllViews()
        // Zweiter Anruf: Er muss sichtbar sein und sich beenden, halten oder zurückholen lassen (nie verstecken).
        for (o in others) addOtherCall(call, st, o)
        when {
            st == Call.STATE_RINGING -> {
                val r = row()
                r.addView(action("Ablehnen", R.drawable.ic_phone_call_end, PhoneUi.red, 76) { safe { call.reject(false, null) } })
                r.addView(action(if (others.isEmpty()) "Annehmen" else "Halten + annehmen", R.drawable.ic_phone_call, PhoneUi.green, 76) { safe { call.answer(VideoProfile.STATE_AUDIO_ONLY) } })
                controls.addView(r)
                if (num(call) != null && call.details?.can(Call.Details.CAPABILITY_RESPOND_VIA_TEXT) == true) {
                    controls.addView(pill("Mit SMS ablehnen", PhoneUi.grey) { chooseReply(call) })
                }
                if (others.isNotEmpty()) {
                    // Laufendes Gespräch beenden und den neuen Anruf annehmen.
                    controls.addView(pill("Auflegen + annehmen", PhoneUi.blue) {
                        for (o in others) safe { o.disconnect() }
                        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({ safe { call.answer(VideoProfile.STATE_AUDIO_ONLY) } }, 700)
                    })
                }
            }
            st == Call.STATE_SELECT_PHONE_ACCOUNT -> {
                for (h in accounts()) controls.addView(pill("Mit " + accountLabel(h) + " anrufen", PhoneUi.blue) { safe { call.phoneAccountSelected(h, false) } })
                controls.addView(pill("Abbrechen", PhoneUi.red) { safe { call.disconnect() } })
            }
            keypad -> {
                for (keys in listOf("123", "456", "789", "*0#")) {
                    val r = row()
                    for (ch in keys) r.addView(key(ch, call))
                    controls.addView(r)
                }
                controls.addView(pill("Zurück", PhoneUi.grey) {
                    keypad = false
                    signature = ""
                    render()
                })
                controls.addView(hangupRow(call))
            }
            else -> {
                val a = row()
                val muted = audio?.isMuted == true
                a.addView(action(if (muted) "Stumm: an" else "Stumm", if (muted) R.drawable.ic_phone_mic_off else R.drawable.ic_phone_mic, if (muted) PhoneUi.blue else PhoneUi.grey) {
                    safe { PhoneCalls.service?.setMuted(!muted) }
                })
                a.addView(action("Tasten", R.drawable.ic_phone_dialpad, PhoneUi.grey) {
                    keypad = true
                    signature = ""
                    render()
                })
                // Notiz zum Gespräch: öffnet Feder mit einer neuen, mit dem Anruf verbundenen Notiz; das Gespräch läuft weiter.
                a.addView(action("Notiz", R.drawable.ic_phone_note, PhoneUi.grey) {
                    safe {
                        startActivity(
                            Intent(this, MainActivity::class.java).apply {
                                action = QuickNoteWidget.ACTION_CALL_NOTE
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                            },
                        )
                    }
                })
                val d = call.details
                if (d != null && (d.can(Call.Details.CAPABILITY_HOLD) || d.can(Call.Details.CAPABILITY_SUPPORT_HOLD))) {
                    val held = st == Call.STATE_HOLDING
                    a.addView(action(if (held) "Fortsetzen" else "Halten", if (held) R.drawable.ic_phone_play else R.drawable.ic_phone_pause, if (held) PhoneUi.blue else PhoneUi.grey) {
                        safe { if (held) call.unhold() else call.hold() }
                    })
                }
                controls.addView(a)
                routeRow(audio)?.let { controls.addView(it) }
                if (others.isEmpty() && (st == Call.STATE_ACTIVE || st == Call.STATE_HOLDING)) {
                    controls.addView(pill("Weiteren Anruf starten", PhoneUi.grey) { askSecondNumber(call) })
                }
                controls.addView(hangupRow(call))
            }
        }
    }

    private fun num(call: Call) = PhoneCalls.number(call)

    private var dialog: AlertDialog? = null

    private fun dialogBuilder() = AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)

    /** Die eigenen Ablehn-Texte; Android verschickt die SMS über die SMS-App. */
    private fun chooseReply(call: Call) {
        val texts = RejectReplies.load(this).filter { it.isNotBlank() }
        val items = (texts + "Eigener Text …").toTypedArray()
        dialog = dialogBuilder()
            .setTitle("Ablehnen und SMS senden")
            .setItems(items) { _, i ->
                if (i < texts.size) safe { call.reject(true, texts[i]) } else typeReply(call)
            }
            .setNegativeButton("Abbrechen", null)
            .show()
    }

    private fun typeReply(call: Call) {
        val input = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_MULTI_LINE
        }
        dialog = dialogBuilder()
            .setTitle("SMS-Text")
            .setView(input)
            .setPositiveButton("Senden") { _, _ ->
                val t = input.text.toString().trim()
                if (t.isNotEmpty()) safe { call.reject(true, t) }
            }
            .setNegativeButton("Abbrechen", null)
            .show()
    }

    private var secondInput: EditText? = null
    private var secondAccount: PhoneAccountHandle? = null

    /** Zweiter Anruf: Nummer tippen oder aus den Kontakten wählen; Android hält das erste Gespräch. */
    private fun askSecondNumber(call: Call) {
        secondAccount = call.details?.accountHandle
        val input = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_PHONE
            hint = "Nummer"
        }
        secondInput = input
        dialog = dialogBuilder()
            .setTitle("Weiteren Anruf starten")
            .setView(input)
            .setPositiveButton("Anrufen") { _, _ -> placeSecond(input.text.toString()) }
            .setNeutralButton("Kontakte") { _, _ ->
                safe { startActivityForResult(Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI), PICK_CONTACT) }
            }
            .setNegativeButton("Abbrechen", null)
            .show()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_CONTACT || resultCode != RESULT_OK) return
        val uri = data?.data ?: return
        safe {
            contentResolver.query(uri, arrayOf(ContactsContract.CommonDataKinds.Phone.NUMBER), null, null, null)?.use {
                if (it.moveToFirst()) placeSecond(it.getString(0).orEmpty())
            }
        }
    }

    private fun placeSecond(raw: String) {
        val number = raw.filter { it.isDigit() || it == '+' || it == '*' || it == '#' }
        if (number.isEmpty()) return
        try {
            val extras = Bundle()
            secondAccount?.let { extras.putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, it) }
            getSystemService(TelecomManager::class.java).placeCall(Uri.fromParts("tel", number, null), extras)
        } catch (_: Throwable) {
            Toast.makeText(this, "Der zweite Anruf ließ sich nicht starten.", Toast.LENGTH_LONG).show()
        }
    }

    /** Karte für einen weiteren Anruf: Name und Zustand, dazu Wechseln, Auflegen, Zusammenführen. */
    private fun addOtherCall(call: Call, st: Int, o: Call) {
        val os = PhoneCalls.stateOf(o)
        val label = when (os) {
            Call.STATE_HOLDING -> "wartet"
            Call.STATE_RINGING -> "klingelt"
            Call.STATE_ACTIVE -> "läuft"
            else -> "wird verbunden"
        }
        controls.addView(
            TextView(this).apply {
                text = "Zweiter Anruf: ${PhoneCalls.displayName(this@InCallActivity, o)} ($label)"
                textSize = 16f
                setTextColor(Color.rgb(240, 190, 90))
                gravity = Gravity.CENTER
                setPadding(0, PhoneUi.dp(this@InCallActivity, 6), 0, PhoneUi.dp(this@InCallActivity, 2))
            },
        )
        if (st == Call.STATE_RINGING) return
        val r = row()
        if (os == Call.STATE_HOLDING || os == Call.STATE_ACTIVE) {
            r.addView(action("Wechseln", R.drawable.ic_phone_play, PhoneUi.blue, 60) {
                safe {
                    if (st == Call.STATE_ACTIVE) call.hold()
                    if (os == Call.STATE_HOLDING) o.unhold()
                }
            })
        }
        if (os == Call.STATE_HOLDING && st == Call.STATE_ACTIVE) {
            // Konferenz: beide Anrufe zusammenschalten. Ob es geht, entscheidet das Netz; sonst kommt ein Hinweis.
            r.addView(action("Konferenz", R.drawable.ic_phone_call, PhoneUi.green, 60) {
                safe {
                    val ok = call.details?.can(Call.Details.CAPABILITY_MERGE_CONFERENCE) == true ||
                        o.details?.can(Call.Details.CAPABILITY_MERGE_CONFERENCE) == true ||
                        call.conferenceableCalls.contains(o)
                    call.conference(o)
                    if (!ok) android.widget.Toast.makeText(this, "Dein Netz oder die SIM meldet keine Konferenz. Falls nichts passiert, ist sie dort nicht freigeschaltet.", android.widget.Toast.LENGTH_LONG).show()
                }
            })
        }
        r.addView(action("Auflegen", R.drawable.ic_phone_call_end, PhoneUi.red, 60) { safe { o.disconnect() } })
        controls.addView(r)
    }

    private fun hangupRow(call: Call): LinearLayout {
        val r = row()
        r.addView(action("Auflegen", R.drawable.ic_phone_call_end, PhoneUi.red, 72) { safe { call.disconnect() } })
        return r
    }

    /** Eine Wähltaste: Ton läuft, solange der Finger auf der Taste liegt. */
    private fun key(ch: Char, call: Call): LinearLayout {
        val circle = PhoneUi.iconCircle(this, R.drawable.ic_phone_dialpad, PhoneUi.grey, 64, 1)
        circle.removeAllViews()
        circle.addView(
            TextView(this).apply {
                text = ch.toString()
                textSize = 26f
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
                layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            },
        )
        circle.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    safe { call.playDtmfTone(ch) }
                    typed.append(ch)
                    tvTyped.text = typed.toString()
                    tvTyped.visibility = View.VISIBLE
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> safe { call.stopDtmfTone() }
            }
            true
        }
        return LinearLayout(this).apply {
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            addView(circle)
        }
    }

    /** Audio-Wege (Hörer, Lautsprecher, Bluetooth, Kabel-Headset): nur die, die das Telefon gerade anbietet. */
    private fun routeRow(audio: CallAudioState?): LinearLayout? {
        if (audio == null) return null
        val mask = audio.supportedRouteMask
        val routes = listOf(
            Triple(CallAudioState.ROUTE_EARPIECE, "Hörer", R.drawable.ic_phone_earpiece),
            Triple(CallAudioState.ROUTE_SPEAKER, "Lautsprecher", R.drawable.ic_phone_volume_up),
            Triple(CallAudioState.ROUTE_BLUETOOTH, "Bluetooth", R.drawable.ic_phone_bluetooth),
            Triple(CallAudioState.ROUTE_WIRED_HEADSET, "Headset", R.drawable.ic_phone_headset),
        ).filter { (mask and it.first) != 0 }
        if (routes.size < 2) return null
        val r = row()
        for ((route, label, icon) in routes) {
            r.addView(action(label, icon, if (audio.route == route) PhoneUi.blue else PhoneUi.grey) {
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
