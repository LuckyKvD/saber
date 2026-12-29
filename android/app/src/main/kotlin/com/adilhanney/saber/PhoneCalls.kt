package com.adilhanney.saber

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.ContactsContract
import android.telecom.Call
import android.telecom.CallAudioState
import android.telecom.TelecomManager

/**
 * Gemeinsamer Zustand für Feders Anrufe. Läuft im eigenen Prozess ":call", getrennt von der
 * Flutter-App: stürzt Feder ab oder wird aus dem Speicher geworfen, bleibt der Anruf bedienbar.
 * Alles hier läuft im Hauptfaden dieses Prozesses (Android ruft den InCallService dort auf).
 */
object PhoneCalls {
    const val CHANNEL = "feder_calls"
    const val NOTIFICATION_ID = 4715
    const val ACTION_ANSWER = "com.adilhanney.saber.call.ANSWER"
    const val ACTION_DECLINE = "com.adilhanney.saber.call.DECLINE"
    const val ACTION_HANGUP = "com.adilhanney.saber.call.HANGUP"

    val calls = ArrayList<Call>()
    var service: FederInCallService? = null

    /** Anrufe ohne Rufnummer, die nicht angezeigt werden sollen. */
    val quiet = HashSet<Call>()

    private var appContext: Context? = null
    private val listeners = ArrayList<() -> Unit>()
    private val names = HashMap<String, String?>()
    private var proximity: PowerManager.WakeLock? = null

    val callback = object : Call.Callback() {
        override fun onStateChanged(call: Call, state: Int) = sync()
        override fun onDetailsChanged(call: Call, details: Call.Details) = sync()
        override fun onChildrenChanged(call: Call, children: MutableList<Call>) = sync()
    }

    fun attach(ctx: Context) {
        appContext = ctx.applicationContext
    }

    fun listen(l: () -> Unit) {
        listeners.add(l)
    }

    fun unlisten(l: () -> Unit) {
        listeners.remove(l)
    }

    @Suppress("DEPRECATION")
    fun stateOf(c: Call): Int = c.state

    /** Nur Anrufe der obersten Ebene: Teilnehmer einer Konferenz stehen unter ihrem Konferenz-Anruf. */
    fun top(): List<Call> = calls.filter { it.parent == null && !(it in quiet && stateOf(it) == Call.STATE_RINGING) }

    /** Der Anruf, der gerade im Vordergrund stehen soll: klingelnder zuerst, dann laufender, dann gehaltener. */
    fun primary(): Call? = top().let { calls ->
        calls.firstOrNull { stateOf(it) == Call.STATE_RINGING }
            ?: calls.firstOrNull {
                val s = stateOf(it)
                s != Call.STATE_HOLDING && s != Call.STATE_DISCONNECTED && s != Call.STATE_DISCONNECTING
            }
            ?: calls.firstOrNull { stateOf(it) == Call.STATE_HOLDING }
            ?: calls.firstOrNull()
    }

    @Suppress("DEPRECATION")
    fun audio(): CallAudioState? = try {
        service?.callAudioState
    } catch (_: Throwable) {
        null
    }

    /** Gespräch kam zustande oder wurde selbst gewählt (Rückruf): dann ist ein verpasster Anruf erledigt. */
    fun wasAnswered(c: Call): Boolean {
        val d = c.details ?: return false
        return d.connectTimeMillis > 0L ||
            (android.os.Build.VERSION.SDK_INT >= 29 && d.callDirection == Call.Details.DIRECTION_OUTGOING)
    }

    fun number(c: Call): String? = c.details?.handle?.schemeSpecificPart?.takeIf { it.isNotBlank() }

    fun contactName(ctx: Context, number: String): String? {
        if (names.containsKey(number)) return names[number]
        var found: String? = null
        try {
            val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
            ctx.contentResolver.query(uri, arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) found = it.getString(0)
            }
        } catch (_: Throwable) {
        }
        names[number] = found
        return found
    }

    private val photos = HashMap<String, Bitmap?>()
    private val photoLoading = HashSet<String>()

    /**
     * Kontaktfoto zur Nummer aus dem Android-Kontaktspeicher (dorthin spielt die Kontakt-Synchronisation
     * auch die Fotos, falls sie sie überträgt). Gibt sofort den Zwischenspeicher zurück; beim ersten
     * Mal wird im Hintergrund geladen und danach [sync] aufgerufen. Null = (noch) kein Foto.
     */
    fun photo(ctx: Context, number: String): Bitmap? {
        synchronized(photos) {
            if (photos.containsKey(number)) return photos[number]
            if (!photoLoading.add(number)) return null
        }
        val app = ctx.applicationContext
        Thread {
            var bmp: Bitmap? = null
            try {
                val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
                var photoUri: String? = null
                app.contentResolver.query(uri, arrayOf(ContactsContract.PhoneLookup.PHOTO_URI), null, null, null)?.use {
                    if (it.moveToFirst()) photoUri = it.getString(0)
                }
                val pu = photoUri
                if (pu != null) bmp = decodeSmall(app, Uri.parse(pu))
            } catch (_: Throwable) {
            }
            synchronized(photos) {
                photos[number] = bmp
                photoLoading.remove(number)
            }
            if (bmp != null) Handler(Looper.getMainLooper()).post { sync() }
        }.start()
        return null
    }

    /** Lädt ein Bild höchstens etwa 400 Pixel groß (Speicher schonen). */
    private fun decodeSmall(ctx: Context, uri: Uri): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        ctx.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        val longest = maxOf(bounds.outWidth, bounds.outHeight)
        while (longest / (sample * 2) >= 400) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        return ctx.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
    }

    @Suppress("DEPRECATION")
    private fun isEmergency(number: String): Boolean = try {
        android.telephony.PhoneNumberUtils.isEmergencyNumber(number)
    } catch (_: Throwable) {
        false
    }

    /** Anzeigename: Kontaktname, sonst vom Netz gemeldeter Name, sonst die Nummer. */
    fun displayName(ctx: Context, c: Call): String {
        val d = c.details
        if (c.children.isNotEmpty()) return "Konferenz (${c.children.size})"
        val num = number(c)
        if (num != null && isEmergency(num)) return "Notruf"
        val contact = if (num != null) contactName(ctx, num) else null
        return contact
            ?: d?.callerDisplayName?.takeIf { it.isNotBlank() }
            ?: num
            ?: if (d?.handlePresentation == TelecomManager.PRESENTATION_RESTRICTED) "Rufnummer unterdrückt" else "Unbekannter Anrufer"
    }

    /** Name der SIM-Karte, nur wenn das Telefon mehrere hat (sonst wäre es Lärm). */
    fun simLabel(ctx: Context, c: Call): String? = try {
        val tm = ctx.getSystemService(TelecomManager::class.java)
        val handle = c.details?.accountHandle
        if (handle == null || tm.callCapablePhoneAccounts.size < 2) null
        else tm.getPhoneAccount(handle)?.label?.toString()
    } catch (_: Throwable) {
        null
    }

    fun stateText(c: Call): String = when (stateOf(c)) {
        Call.STATE_RINGING -> "Eingehender Anruf"
        Call.STATE_DIALING, Call.STATE_CONNECTING, Call.STATE_NEW -> "Wählt …"
        Call.STATE_SELECT_PHONE_ACCOUNT -> "SIM-Karte wählen"
        Call.STATE_ACTIVE -> "Im Gespräch"
        Call.STATE_HOLDING -> "Gehalten"
        Call.STATE_DISCONNECTING, Call.STATE_DISCONNECTED -> "Wird beendet …"
        else -> ""
    }

    fun duration(c: Call): String {
        val t = c.details?.connectTimeMillis ?: 0L
        if (t <= 0L || stateOf(c) != Call.STATE_ACTIVE && stateOf(c) != Call.STATE_HOLDING) return ""
        val s = ((System.currentTimeMillis() - t) / 1000).coerceAtLeast(0)
        val h = s / 3600
        val m = (s % 3600) / 60
        val sec = s % 60
        return if (h > 0) "%d:%02d:%02d".format(h, m, sec) else "%02d:%02d".format(m, sec)
    }

    /** Nach jeder Änderung: Näherungssensor, Benachrichtigung, Anzeige. */
    fun sync() {
        val ctx = appContext ?: return
        try {
            updateProximity(ctx)
        } catch (_: Throwable) {
        }
        try {
            updateNotification(ctx)
        } catch (_: Throwable) {
        }
        try {
            MiniBar.update(ctx)
        } catch (_: Throwable) {
        }
        try {
            val cur = primary()
            if (cur != null && stateOf(cur) != Call.STATE_DISCONNECTED && stateOf(cur) != Call.STATE_DISCONNECTING) {
                val n = number(cur)
                ActiveCallFile.update(
                    ctx, n, if (n != null) contactName(ctx, n) else null,
                    cur.details?.creationTimeMillis ?: System.currentTimeMillis(),
                )
            } else {
                ActiveCallFile.clear(ctx)
            }
        } catch (_: Throwable) {
        }
        for (l in listeners.toList()) l()
    }

    /** Lautsprecher an/aus: zurück geht es auf Bluetooth, wenn vorhanden, sonst auf Hörer oder Kabel-Headset. */
    @Suppress("DEPRECATION")
    fun toggleSpeaker() {
        val a = audio() ?: return
        val s = service ?: return
        try {
            if (a.route == CallAudioState.ROUTE_SPEAKER) {
                val bt = (a.supportedRouteMask and CallAudioState.ROUTE_BLUETOOTH) != 0
                s.setAudioRoute(if (bt) CallAudioState.ROUTE_BLUETOOTH else CallAudioState.ROUTE_WIRED_OR_EARPIECE)
            } else {
                s.setAudioRoute(CallAudioState.ROUTE_SPEAKER)
            }
        } catch (_: Throwable) {
        }
    }

    fun openUi(ctx: Context) {
        try {
            ctx.startActivity(uiIntent(ctx))
        } catch (_: Throwable) {
            // Hintergrundstart kann Android verweigern; die Benachrichtigung öffnet den Bildschirm dann.
        }
    }

    private fun uiIntent(ctx: Context) =
        Intent(ctx, InCallActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)

    /** Bildschirm aus beim Ohr-Halten: Näherungssensor nur, wenn ein Gespräch über den Hörer läuft. */
    private fun updateProximity(ctx: Context) {
        val pm = ctx.getSystemService(PowerManager::class.java) ?: return
        val inCall = calls.any {
            val s = stateOf(it)
            s == Call.STATE_ACTIVE || s == Call.STATE_DIALING || s == Call.STATE_CONNECTING
        }
        val want = inCall && audio()?.route == CallAudioState.ROUTE_EARPIECE
        if (want && proximity == null && pm.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
            proximity = pm.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "feder:call").also {
                it.setReferenceCounted(false)
                it.acquire(4 * 60 * 60 * 1000L)
            }
        } else if (!want) {
            releaseProximity()
        }
    }

    fun releaseProximity() {
        try {
            proximity?.let { if (it.isHeld) it.release() }
        } catch (_: Throwable) {
        }
        proximity = null
    }

    private fun ensureChannel(nm: NotificationManager) {
        if (nm.getNotificationChannel(CHANNEL) != null) return
        // Klingelton und Vibration macht Android selbst; der Kanal bleibt still, sonst klingelt es doppelt.
        val ch = NotificationChannel(CHANNEL, "Anrufe", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(null, null)
            enableVibration(false)
            description = "Eingehende und laufende Anrufe"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        nm.createNotificationChannel(ch)
    }

    private fun actionIntent(ctx: Context, action: String, code: Int): PendingIntent =
        PendingIntent.getBroadcast(
            ctx,
            code,
            Intent(ctx, CallActionReceiver::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun action(ctx: Context, label: String, pi: PendingIntent): Notification.Action =
        Notification.Action.Builder(Icon.createWithResource(ctx, android.R.drawable.sym_action_call), label, pi).build()

    private fun updateNotification(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        val call = primary()
        if (call == null) {
            nm.cancel(NOTIFICATION_ID)
            return
        }
        ensureChannel(nm)
        val ringing = stateOf(call) == Call.STATE_RINGING
        val open = PendingIntent.getActivity(ctx, 0, uiIntent(ctx), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val b = Notification.Builder(ctx, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_phone_call)
            .setContentTitle(displayName(ctx, call))
            .setContentText(stateText(call))
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
        if (ringing) {
            b.setFullScreenIntent(open, true)
            b.addAction(action(ctx, "Ablehnen", actionIntent(ctx, ACTION_DECLINE, 1)))
            b.addAction(action(ctx, "Annehmen", actionIntent(ctx, ACTION_ANSWER, 2)))
        } else {
            b.addAction(action(ctx, "Auflegen", actionIntent(ctx, ACTION_HANGUP, 3)))
        }
        nm.notify(NOTIFICATION_ID, b.build())
    }
}
