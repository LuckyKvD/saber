package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.provider.CallLog
import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.os.Bundle
import android.provider.MediaStore
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileOutputStream
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK
import org.bouncycastle.crypto.generators.Argon2BytesGenerator
import org.bouncycastle.crypto.params.Argon2Parameters

class MainActivity: FlutterFragmentActivity() {
    // Feder-Sprachnotizen: Aufnahme und Wiedergabe (siehe VoiceChannel).
    private val voice by lazy { VoiceChannel(this) }
    private val calls by lazy { CallStateChannel(this) }
    private val speech by lazy { SpeechChannel(this) }
    private val battery by lazy { BatteryChannel(this) }
    private val mlTranslate by lazy { MlTranslateChannel(this) }
    private val mediaSave by lazy { MediaSaveChannel(this) }
    private val calMirror by lazy { CalendarMirror(this) }
    private val contactsBridge by lazy { ContactsBridge(this) }
    private val launcher by lazy { LauncherChannel(this) }
    private val watchdog by lazy { RenderWatchdog(this) }
    private val widgetHost by lazy { WidgetHosting(this) }
    private val extFile by lazy { ExternalFileChannel(this) }
    private val health by lazy { HealthChannel(this) }
    private val secondScreen by lazy { SecondScreen(this) }
    private val bigVideo by lazy { BigVideo(this) }
    private val gameVoice by lazy { GameVoice(this) }

    // Feder-Tischrechner: kurze Geräusche über SoundPool (geringe Verzögerung).
    private var calcPool: android.media.SoundPool? = null
    private val calcIds = HashMap<String, Int>()

    // Feder-Startseite: letzte Anrufe lesen (READ_CALL_LOG, nur anzeigen).
    private var callPermResult: MethodChannel.Result? = null

    // Feder-Telefon: direkt anrufen (CALL_PHONE); ohne Berechtigung übernimmt Dart den Wähler.
    private var dialPermResult: MethodChannel.Result? = null
    private var dialPending: String? = null
    private var dialPendingSim: String? = null
    private var dialPendingVoicemail = false

    private fun hasCallPhone() =
        checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED

    private fun placeCall(number: String): Boolean = try {
        val intent = android.content.Intent(
            android.content.Intent.ACTION_CALL,
            android.net.Uri.fromParts("tel", number, null),
        )
        startActivity(intent)
        true
    } catch (e: Exception) {
        false
    }

    private var soundPool: android.media.SoundPool? = null
    private val soundIds = HashMap<String, Int>()
    private val soundReady = HashSet<Int>()

    private fun registerSoundChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/gamesound")
            .setMethodCallHandler { call, result ->
                if (call.method != "play") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val name = call.argument<String>("name") ?: ""
                    val volume = (call.argument<Double>("volume") ?: 0.6).toFloat()
                    if (!Regex("[a-z_]+").matches(name)) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    // Wettertöne nur, wenn das Gerät nicht stumm oder auf Vibration steht.
                    if (name in setOf("thunder", "rain", "wind", "sizzle", "snow", "crickets") &&
                        (getSystemService(android.content.Context.AUDIO_SERVICE) as android.media.AudioManager).ringerMode !=
                        android.media.AudioManager.RINGER_MODE_NORMAL
                    ) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    var pool = soundPool
                    if (pool == null) {
                        pool = android.media.SoundPool.Builder()
                            .setMaxStreams(8)
                            .setAudioAttributes(
                                android.media.AudioAttributes.Builder()
                                    .setUsage(android.media.AudioAttributes.USAGE_GAME)
                                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build(),
                            ).build()
                        pool.setOnLoadCompleteListener { _, id, status -> if (status == 0) soundReady.add(id) }
                        soundPool = pool
                    }
                    if (soundIds.isEmpty()) {
                        // Alle Töne auf einmal vorladen, damit schon der zweite Zug klingt.
                        for (n in listOf("card", "piece", "dice", "win", "pyro_laser", "pyro_bomb", "pyro_bang", "pyro_fuelbang", "pyro_fireball", "pyro_ufo", "pyro_low", "pyro_die", "pyro_extra", "pyro_clear", "thunder")) {
                            try {
                                val file = File(cacheDir, "feder_snd_$n.wav")
                                if (!file.exists()) {
                                    val key = io.flutter.FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/sounds/$n.wav")
                                    assets.open(key).use { input -> FileOutputStream(file).use { input.copyTo(it) } }
                                }
                                soundIds[n] = pool.load(file.absolutePath, 1)
                            } catch (e: Exception) {
                            }
                        }
                    }
                    val id = soundIds[name]
                    if (id == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    if (soundReady.contains(id)) pool.play(id, volume, volume, 1, 0, 1f)
                    result.success(soundReady.contains(id))
                } catch (e: Exception) {
                    result.success(false)
                }
            }
    }

    // Pyrojet: Hintergrundmusik (Schleife) und Controller-Rüttler
    private var musicPlayer: android.media.MediaPlayer? = null
    private var musicWanted = false

    private fun registerPyroChannels(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/gamemusic")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "start" -> {
                            val path = call.argument<String>("path")
                            val volume = (call.argument<Double>("volume") ?: 0.5).toFloat()
                            musicPlayer?.release()
                            musicPlayer = null
                            val file: File = if (path != null && File(path).exists()) {
                                File(path)
                            } else {
                                val f = File(cacheDir, "feder_pyro_music.wav")
                                if (!f.exists()) {
                                    val key = io.flutter.FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/sounds/pyro_music.wav")
                                    assets.open(key).use { input -> FileOutputStream(f).use { input.copyTo(it) } }
                                }
                                f
                            }
                            val mp = android.media.MediaPlayer()
                            mp.setAudioAttributes(
                                android.media.AudioAttributes.Builder()
                                    .setUsage(android.media.AudioAttributes.USAGE_GAME)
                                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_MUSIC)
                                    .build(),
                            )
                            mp.setDataSource(file.absolutePath)
                            mp.isLooping = true
                            mp.setVolume(volume, volume)
                            mp.prepare()
                            mp.start()
                            musicPlayer = mp
                            musicWanted = true
                            result.success(true)
                        }
                        "volume" -> {
                            val volume = (call.argument<Double>("volume") ?: 0.5).toFloat()
                            musicPlayer?.setVolume(volume, volume)
                            result.success(true)
                        }
                        "pause" -> {
                            musicWanted = false
                            if (musicPlayer?.isPlaying == true) musicPlayer?.pause()
                            result.success(true)
                        }
                        "resume" -> {
                            musicWanted = true
                            if (musicPlayer?.isPlaying == false) musicPlayer?.start()
                            result.success(true)
                        }
                        "stop" -> {
                            musicWanted = false
                            musicPlayer?.release()
                            musicPlayer = null
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    musicPlayer?.release()
                    musicPlayer = null
                    result.success(false)
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/rumble")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "has" -> result.success(controllerDevices().isNotEmpty())
                        "rumble2" -> result.success(
                            rumbleTwo(
                                (call.argument<Int>("ms") ?: 100).toLong().coerceIn(10, 2000),
                                (call.argument<Int>("low") ?: 0).coerceIn(0, 255),
                                (call.argument<Int>("high") ?: 0).coerceIn(0, 255),
                            ),
                        )
                        "cancel" -> {
                            for (dev in controllerDevices()) {
                                try {
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) dev.vibratorManager.cancel()
                                    @Suppress("DEPRECATION")
                                    dev.vibrator.cancel()
                                } catch (e: Exception) {
                                }
                            }
                            result.success(true)
                        }
                        "rumble" -> {
                            val ms = (call.argument<Int>("ms") ?: 100).toLong().coerceIn(10, 2000)
                            val amp = (call.argument<Int>("amp") ?: 200).coerceIn(1, 255)
                            var done = false
                            for (dev in controllerDevices()) {
                                try {
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                        val vm = dev.vibratorManager
                                        if (vm.vibratorIds.isNotEmpty()) {
                                            vm.vibrate(android.os.CombinedVibration.createParallel(android.os.VibrationEffect.createOneShot(ms, amp)))
                                            done = true
                                            continue
                                        }
                                    }
                                    @Suppress("DEPRECATION")
                                    val v = dev.vibrator
                                    if (v.hasVibrator()) {
                                        v.vibrate(android.os.VibrationEffect.createOneShot(ms, amp))
                                        done = true
                                    }
                                } catch (e: Exception) {
                                }
                            }
                            result.success(done)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.success(false)
                }
            }
    }

    // Tiefenlicht: die Sticks stufenlos an Dart melden. Nur solange das Spiel es verlangt, sonst bleibt alles wie gehabt.
    private var stickChannel: MethodChannel? = null
    private var stickCapture = false

    private fun registerStickChannel(engine: FlutterEngine) {
        stickChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/stick").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "capture") {
                    stickCapture = call.argument<Boolean>("on") ?: false
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun dispatchGenericMotionEvent(ev: android.view.MotionEvent): Boolean {
        if (stickCapture && ev.isFromSource(android.view.InputDevice.SOURCE_JOYSTICK) && ev.action == android.view.MotionEvent.ACTION_MOVE) {
            fun axis(a: Int) = ev.getAxisValue(a).toDouble()
            // Rechter Stick meist auf Z/RZ, bei manchen Controllern auf RX/RY.
            val z = ev.device?.getMotionRange(android.view.MotionEvent.AXIS_Z) != null
            stickChannel?.invokeMethod(
                "axes",
                listOf(
                    axis(android.view.MotionEvent.AXIS_X),
                    axis(android.view.MotionEvent.AXIS_Y),
                    axis(if (z) android.view.MotionEvent.AXIS_Z else android.view.MotionEvent.AXIS_RX),
                    axis(if (z) android.view.MotionEvent.AXIS_RZ else android.view.MotionEvent.AXIS_RY),
                    maxOf(axis(android.view.MotionEvent.AXIS_LTRIGGER), axis(android.view.MotionEvent.AXIS_BRAKE)),
                    maxOf(axis(android.view.MotionEvent.AXIS_RTRIGGER), axis(android.view.MotionEvent.AXIS_GAS)),
                    axis(android.view.MotionEvent.AXIS_HAT_X),
                    axis(android.view.MotionEvent.AXIS_HAT_Y),
                ),
            )
            return true
        }
        return super.dispatchGenericMotionEvent(ev)
    }

    /** Zwei Motoren getrennt ansteuern; mit nur einem zählt der stärkere Wert. */
    private fun rumbleTwo(ms: Long, low: Int, high: Int): Boolean {
        var done = false
        for (dev in controllerDevices()) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = dev.vibratorManager
                    val ids = vm.vibratorIds
                    if (ids.size >= 2) {
                        val both = android.os.CombinedVibration.startParallel()
                        if (low > 0) both.addVibrator(ids[0], android.os.VibrationEffect.createOneShot(ms, low))
                        if (high > 0) both.addVibrator(ids[1], android.os.VibrationEffect.createOneShot(ms, high))
                        if (low > 0 || high > 0) vm.vibrate(both.combine())
                        done = true
                        continue
                    }
                }
                @Suppress("DEPRECATION")
                val v = dev.vibrator
                val amp = maxOf(low, high)
                if (v.hasVibrator() && amp > 0) {
                    v.vibrate(android.os.VibrationEffect.createOneShot(ms, amp))
                    done = true
                }
            } catch (e: Exception) {
            }
        }
        return done
    }

    private fun controllerDevices(): List<android.view.InputDevice> {
        val l = ArrayList<android.view.InputDevice>()
        for (id in android.view.InputDevice.getDeviceIds()) {
            val d = android.view.InputDevice.getDevice(id) ?: continue
            val src = d.sources
            if ((src and android.view.InputDevice.SOURCE_GAMEPAD) == android.view.InputDevice.SOURCE_GAMEPAD ||
                (src and android.view.InputDevice.SOURCE_JOYSTICK) == android.view.InputDevice.SOURCE_JOYSTICK
            ) l.add(d)
        }
        return l
    }

    private fun registerScreenChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/screen")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "keepOn" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        runOnUiThread {
                            if (on) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun registerFrameChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/frame")
            .setMethodCallHandler { call, result ->
                if (call.method != "frame") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val uri = call.argument<String>("uri")
                val width = call.argument<Int>("width") ?: 342
                if (uri == null) {
                    result.error("args", "uri fehlt", null)
                    return@setMethodCallHandler
                }
                Thread {
                    var bytes: ByteArray? = null
                    val r = android.media.MediaMetadataRetriever()
                    try {
                        r.setDataSource(this, Uri.parse(uri))
                        val dur = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                        // ~18 % der Laufzeit: meist hinter Vorspann und Schwarzbild
                        val at = (dur * 1000L * 18L) / 100L
                        var bmp = r.getFrameAtTime(at, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            ?: r.getFrameAtTime(-1)
                        if (bmp != null) {
                            if (bmp.width > width) {
                                val h = (bmp.height.toLong() * width / bmp.width).toInt().coerceAtLeast(1)
                                bmp = Bitmap.createScaledBitmap(bmp, width, h, true)
                            }
                            val out = java.io.ByteArrayOutputStream()
                            bmp.compress(Bitmap.CompressFormat.JPEG, 82, out)
                            bytes = out.toByteArray()
                        }
                    } catch (t: Throwable) {
                        bytes = null
                    } finally {
                        try { r.release() } catch (_: Throwable) {}
                    }
                    runOnUiThread { result.success(bytes) }
                }.start()
            }
    }

    // Feder-Kino: System-Bild-in-Bild
    private var pipEnabled = false
    private var pipChannel: MethodChannel? = null

    private fun pipParams(w: Int, h: Int): android.app.PictureInPictureParams {
        // Seitenverhältnis muss zwischen 1:2,39 und 2,39:1 liegen
        var ww = w.coerceAtLeast(1)
        var hh = h.coerceAtLeast(1)
        val r = ww.toDouble() / hh.toDouble()
        if (r > 2.39) { ww = 239; hh = 100 } else if (r < 1.0 / 2.39) { ww = 100; hh = 239 }
        val b = android.app.PictureInPictureParams.Builder().setAspectRatio(android.util.Rational(ww, hh))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) b.setAutoEnterEnabled(pipEnabled)
        return b.build()
    }

    // Home-Taste, während Feder selbst das kleine Fenster ist: Feder wieder groß machen,
    // der Film läuft dann in Feders eigenem Mini-Fenster weiter.
    private var leavingPip = false

    fun homeKeyPressed() {
        // Beim Öffnen des Videofensters für einen App-Start meldet sich der Startbildschirm: nicht zurückholen.
        if (SystemClock.elapsedRealtime() - launchAt < 3000) return
        leavePipForHome()
        // Geht das kleine Fenster erst durch denselben Tastendruck auf, noch einmal nachsehen.
        window.decorView.postDelayed({ leavePipForHome() }, 700)
    }

    private fun leavePipForHome() {
        if (leavingPip || Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isInPictureInPictureMode) return
        leavingPip = true
        pipChannel?.invokeMethod("home-from-pip", null)
        try {
            // Sonst ginge beim Zurückstellen gleich wieder ein kleines Fenster auf.
            pipEnabled = false
            setPictureInPictureParams(pipParams(16, 9))
        } catch (_: Throwable) {}
        // Ein kleines Fenster lässt sich nicht direkt vergrößern: nach hinten stellen und neu holen.
        moveTaskToBack(true)
        val app = applicationContext
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            leavingPip = false
            try {
                app.startActivity(
                    Intent(app, MainActivity::class.java)
                        .setAction(Intent.ACTION_MAIN)
                        .addCategory(Intent.CATEGORY_HOME)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                )
            } catch (_: Throwable) {}
        }, 350)
    }

    companion object {
        var running = java.lang.ref.WeakReference<MainActivity>(null)
    }

    private var pipW = 16
    private var pipH = 9

    private var launchAt = 0L

    private fun note(text: String) = android.widget.Toast.makeText(applicationContext, text, android.widget.Toast.LENGTH_LONG).show()

    // Erst das Videofenster öffnen, dann die App starten: Nach dem Start ist es für manche Apps zu spät.
    fun launchOverVideo(start: () -> Unit) {
        if (!pipEnabled || Build.VERSION.SDK_INT < Build.VERSION_CODES.O || isInPictureInPictureMode) {
            start()
            return
        }
        launchAt = SystemClock.elapsedRealtime()
        val opened = try { enterPictureInPictureMode(pipParams(pipW, pipH)) } catch (_: Throwable) { false }
        if (!opened) {
            launchAt = 0L
            note("Videofenster: Android hat es abgelehnt.")
            start()
            return
        }
        val handler = android.os.Handler(android.os.Looper.getMainLooper())
        handler.postDelayed({
            try { start() } catch (_: Throwable) { note("Die App lässt sich nicht starten.") }
        }, 450)
        handler.postDelayed({
            if (!isInPictureInPictureMode) note("Videofenster: ging auf und wurde wieder geschlossen.")
        }, 2500)
    }

    // Aus Feder wurde gerade eine andere App gestartet: Läuft ein Film, geht er ins Videofenster darüber.
    fun videoWindowAfterLaunch() {
        if (!pipEnabled || Build.VERSION.SDK_INT < Build.VERSION_CODES.O || isInPictureInPictureMode) return
        try { enterPictureInPictureMode(pipParams(pipW, pipH)) } catch (_: Throwable) {}
    }

    private fun registerPipChannel(engine: FlutterEngine) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/pip")
        pipChannel = ch
        running = java.lang.ref.WeakReference(this)
        ch.setMethodCallHandler { call, result ->
            val w = call.argument<Int>("w") ?: 16
            val h = call.argument<Int>("h") ?: 9
            when (call.method) {
                "set" -> {
                    pipW = w
                    pipH = h
                    pipEnabled = call.argument<Boolean>("enabled") ?: false
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) setPictureInPictureParams(pipParams(w, h))
                    } catch (_: Throwable) {}
                    result.success(null)
                }
                "enter" -> {
                    try {
                        result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && enterPictureInPictureMode(pipParams(w, h)))
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    // Vor Android 12 gibt es kein Auto-Eintreten: beim Verlassen der App selbst eintreten.
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            try { enterPictureInPictureMode(pipParams(16, 9)) } catch (_: Throwable) {}
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("pip", isInPictureInPictureMode)
    }

    private fun registerPhoneChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/phone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(hasCallPhone())
                    "call" -> {
                        val number = call.argument<String>("number")
                        val sim = call.argument<String>("sim")
                        if (number.isNullOrBlank()) {
                            result.error("args", "Nummer fehlt", null)
                        } else if (hasCallPhone()) {
                            result.success(if (sim.isNullOrBlank()) placeCall(number) else PhoneSims.call(this, number, sim))
                        } else if (dialPermResult != null) {
                            result.error("busy", "Anfrage läuft bereits", null)
                        } else {
                            dialPermResult = result
                            dialPending = number
                            dialPendingSim = sim
                            dialPendingVoicemail = false
                            requestPermissions(arrayOf(Manifest.permission.CALL_PHONE), 4713)
                        }
                    }
                    "sims" -> result.success(PhoneSims.list(this))
                    "voicemail" -> {
                        val sim = call.argument<String>("sim")
                        if (hasCallPhone()) {
                            result.success(PhoneSims.voicemail(this, sim))
                        } else if (dialPermResult != null) {
                            result.error("busy", "Anfrage läuft bereits", null)
                        } else {
                            dialPermResult = result
                            dialPending = null
                            dialPendingSim = sim
                            dialPendingVoicemail = true
                            requestPermissions(arrayOf(Manifest.permission.CALL_PHONE), 4713)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun registerCallLogChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/calllog")
            .setMethodCallHandler { call, result ->
                val granted = checkSelfPermission(Manifest.permission.READ_CALL_LOG) == PackageManager.PERMISSION_GRANTED
                when (call.method) {
                    "status" -> result.success(granted)
                    "request" -> {
                        if (granted) {
                            result.success(true)
                        } else if (callPermResult != null) {
                            result.error("busy", "Anfrage läuft bereits", null)
                        } else {
                            callPermResult = result
                            requestPermissions(arrayOf(Manifest.permission.READ_CALL_LOG), 4711)
                        }
                    }
                    "requestWrite" -> {
                        if (checkSelfPermission(Manifest.permission.WRITE_CALL_LOG) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else if (callPermResult != null) {
                            result.error("busy", "Anfrage läuft bereits", null)
                        } else {
                            callPermResult = result
                            requestPermissions(arrayOf(Manifest.permission.WRITE_CALL_LOG), 4711)
                        }
                    }
                    "delete" -> {
                        // Ein Eintrag (Zeitpunkt und Nummer) oder alle Einträge einer Nummer.
                        val number = call.argument<String>("number").orEmpty()
                        val date = call.argument<Number>("date")?.toLong()
                        result.success(
                            try {
                                if (date != null) {
                                    contentResolver.delete(
                                        CallLog.Calls.CONTENT_URI,
                                        CallLog.Calls.DATE + " = ? AND IFNULL(" + CallLog.Calls.NUMBER + ", '') = ?",
                                        arrayOf(date.toString(), number),
                                    )
                                } else if (number.isNotEmpty()) {
                                    contentResolver.delete(CallLog.Calls.CONTENT_URI, CallLog.Calls.NUMBER + " = ?", arrayOf(number))
                                } else 0
                            } catch (_: Throwable) {
                                -1
                            },
                        )
                    }
                    "recent" -> {
                        if (!granted) {
                            result.error("denied", "Keine Berechtigung", null)
                        } else {
                            val limit = call.argument<Int>("limit") ?: 20
                            // Optional: nur Einträge ab diesem Zeitpunkt (Anrufjournal).
                            val since = call.argument<Number>("since")?.toLong()
                            try {
                                val out = ArrayList<Map<String, Any?>>()
                                contentResolver.query(
                                    CallLog.Calls.CONTENT_URI,
                                    arrayOf(
                                        CallLog.Calls.NUMBER, CallLog.Calls.CACHED_NAME,
                                        CallLog.Calls.TYPE, CallLog.Calls.DATE, CallLog.Calls.DURATION,
                                        CallLog.Calls.PHONE_ACCOUNT_ID,
                                    ),
                                    if (since == null) null else CallLog.Calls.DATE + " > ?",
                                    if (since == null) null else arrayOf(since.toString()),
                                    CallLog.Calls.DATE + " DESC",
                                )?.use { c ->
                                    while (c.moveToNext() && out.size < limit) {
                                        out.add(mapOf(
                                            "number" to c.getString(0),
                                            "name" to c.getString(1),
                                            "type" to c.getInt(2),
                                            "date" to c.getLong(3),
                                            "duration" to c.getLong(4),
                                            "sim" to PhoneSims.labelForId(this@MainActivity, c.getString(5)),
                                        ))
                                    }
                                }
                                result.success(out)
                            } catch (e: Exception) {
                                result.error("failed", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == VoiceChannel.PERMISSION_CODE) {
            voice.onPermission(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
        }
        if (requestCode == CallStateChannel.PERMISSION_CODE) calls.onPermission(grantResults)
        if (requestCode == 4713) {
            val ok = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            val n = dialPending
            val sim = dialPendingSim
            val placed = when {
                !ok -> false
                dialPendingVoicemail -> PhoneSims.voicemail(this, sim)
                n == null -> false
                sim.isNullOrBlank() -> placeCall(n)
                else -> PhoneSims.call(this, n, sim)
            }
            dialPermResult?.success(placed)
            dialPermResult = null
            dialPending = null
            dialPendingSim = null
            dialPendingVoicemail = false
        }
        if (requestCode == 4711) {
            callPermResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            callPermResult = null
        }
    }

    // Feder-Schnellnotiz-Widget: Start über das Widget merken bzw. an Dart melden.
    private var quickNotePending = false
    private var callNotePending = false
    private var widgetAction: String? = null
    private var widgetChannel: MethodChannel? = null

    // Feder-Fotoauswahl: Galerie, Google Fotos, Ente; Bilder werden nativ verkleinert.
    private var photoResult: MethodChannel.Result? = null
    private var photoMaxSize = 2048
    private var cameraFile: File? = null
    private var videoFile: File? = null
    private val photoLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { res ->
        val result = photoResult
        photoResult = null
        if (result != null) handlePhotoResult(result, res.resultCode, res.data)
    }

    // Feder PDF-Labor (Phase 0): Dateiwahl/Anlegen per Storage Access Framework.
    private var pdfLabResult: MethodChannel.Result? = null
    private var pdfLabCreate = false
    private var pdfLabTree = false
    private val pdfLabLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { res ->
        val result = pdfLabResult
        pdfLabResult = null
        if (result != null) PdfLab.onPicked(this, result, res.resultCode, res.data, pdfLabCreate, pdfLabTree)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerPdfLabChannel(flutterEngine)
        registerCryptoChannel(flutterEngine)
        registerArchiveChannel(flutterEngine)
        registerPhotoChannel(flutterEngine)
        registerWidgetChannel(flutterEngine)
        registerLocationChannel(flutterEngine)
        registerCallLogChannel(flutterEngine)
        registerPhoneChannel(flutterEngine)
        registerScreenChannel(flutterEngine)
        registerSoundChannel(flutterEngine)
        gameVoice.register(flutterEngine)
        registerPyroChannels(flutterEngine)
        registerStickChannel(flutterEngine)
        extFile.register(flutterEngine)
        health.register(flutterEngine)
        secondScreen.register(flutterEngine)
        bigVideo.register(flutterEngine)
        FastCrypto.register(flutterEngine)
        registerFrameChannel(flutterEngine)
        registerPipChannel(flutterEngine)
        voice.register(flutterEngine)
        calls.register(flutterEngine)
        speech.register(flutterEngine)
        battery.register(flutterEngine)
        mlTranslate.register(flutterEngine)
        mediaSave.register(flutterEngine)
        launcher.register(flutterEngine)
        watchdog.register(flutterEngine)
        widgetHost.register(flutterEngine)
        calMirror.register(flutterEngine)
        contactsBridge.register(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/ink")
            .setMethodCallHandler { call, result ->
                if (call.method == "recognize") {
                    val lang = call.argument<String>("language") ?: "de"
                    @Suppress("UNCHECKED_CAST")
                    val strokes = call.argument<List<List<List<Double>>>>("strokes")
                    if (strokes == null) {
                        result.error("bad_args", "Striche fehlen", null)
                    } else {
                        try {
                            InkRecognizer.recognize(lang, strokes, result)
                        } catch (t: Throwable) {
                            // Native Fehler (z. B. fehlende Klasse) als Meldung statt Absturz
                            result.error("ink_crash", t.toString(), null)
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }
        // Feder: Blaettergeraeusch (res/raw/page_flip.wav)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/sound")
            .setMethodCallHandler { call, result ->
                if (call.method == "calcInit" || call.method == "calcKey" ||
                    call.method == "calcPrint" || call.method == "calcTotal") {
                    try {
                        if (calcPool == null) {
                            val attrs = android.media.AudioAttributes.Builder()
                                .setUsage(android.media.AudioAttributes.USAGE_GAME)
                                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build()
                            val pool = android.media.SoundPool.Builder()
                                .setMaxStreams(4).setAudioAttributes(attrs).build()
                            for (n in listOf("calc_key", "calc_print", "calc_total")) {
                                val rid = resources.getIdentifier(n, "raw", packageName)
                                if (rid != 0) calcIds[n] = pool.load(this, rid, 1)
                            }
                            calcPool = pool
                        }
                        val key = when (call.method) {
                            "calcKey" -> "calc_key"
                            "calcPrint" -> "calc_print"
                            "calcTotal" -> "calc_total"
                            else -> null
                        }
                        val sid = if (key != null) calcIds[key] else null
                        if (sid != null) calcPool?.play(sid, 1f, 1f, 1, 0, 1f)
                    } catch (e: Throwable) {}
                    result.success(null)
                } else if (call.method == "pageFlip") {
                    try {
                        val id = resources.getIdentifier("page_flip", "raw", packageName)
                        if (id != 0) {
                            val player = android.media.MediaPlayer.create(this, id)
                            player?.setOnCompletionListener { it.release() }
                            player?.start()
                        }
                    } catch (e: Throwable) {}
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        // Feder-App-Sperre: FLAG_SECURE verbirgt den Inhalt in der App-Übersicht.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/secure")
            .setMethodCallHandler { call, result ->
                if (call.method == "setSecure") {
                    val secure = call.arguments as? Boolean ?: false
                    runOnUiThread {
                        if (secure) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    // Feder-Archiv: Fingerabdruck und Schlüsselspeicher, Mehrfachauswahl von PDFs, freier Platz.
    private val archiveKeystore by lazy { ArchiveKeystore(this) }
    private var archivePick: MethodChannel.Result? = null
    private val archivePickLauncher = registerForActivityResult(
        ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        val result = archivePick
        archivePick = null
        if (result != null) {
            Thread {
                val out = uris.map { uri ->
                    try {
                        contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    } catch (e: Exception) {
                        // Lesen geht auch ohne dauerhafte Erlaubnis.
                    }
                    PdfLab.stat(this, uri) + ("uri" to uri.toString())
                }
                runOnUiThread { result.success(out) }
            }.start()
        }
    }

    private fun registerArchiveChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/archive")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(archiveKeystore.status())
                    "seal", "open" -> {
                        val data = call.argument<ByteArray>("data")
                        if (data == null) {
                            result.error("bad_args", "Daten fehlen", null)
                        } else {
                            archiveKeystore.run(call.method == "seal", data, result)
                        }
                    }
                    "freeSpace" -> result.success(ArchiveKeystore.freeSpace(Uri.parse(call.argument<String>("uri") ?: "")))
                    "pickPdfs" -> {
                        if (archivePick != null) {
                            result.error("busy", "Es läuft schon eine Dateiauswahl", null)
                        } else {
                            archivePick = result
                            try {
                                archivePickLauncher.launch(arrayOf("application/pdf"))
                            } catch (e: ActivityNotFoundException) {
                                archivePick = null
                                result.error("no_picker", e.toString(), null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun registerPdfLabChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/pdflib")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick", "create", "pickTree" -> {
                        if (pdfLabResult != null) {
                            result.error("busy", "Es läuft schon eine Dateiauswahl", null)
                            return@setMethodCallHandler
                        }
                        val create = call.method == "create"
                        val tree = call.method == "pickTree"
                        val intent = if (tree) {
                            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                        } else if (create) {
                            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/pdf"
                                putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "feder-test.pdf")
                            }
                        } else {
                            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/pdf"
                            }
                        }
                        intent.addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                        )
                        pdfLabResult = result
                        pdfLabCreate = create
                        pdfLabTree = tree
                        try {
                            pdfLabLauncher.launch(intent)
                        } catch (e: ActivityNotFoundException) {
                            pdfLabResult = null
                            result.error("no_picker", e.toString(), null)
                        }
                    }
                    else -> Thread {
                        try {
                            val out = PdfLab.handle(this, call.method, call)
                            runOnUiThread { result.success(out) }
                        } catch (t: Throwable) {
                            runOnUiThread { result.error("pdflab_" + call.method, t.toString(), null) }
                        }
                    }.start()
                }
            }
    }

    // Feder-Tagebuch: Standort über den Android-LocationManager (keine Google-Dienste).
    private fun registerLocationChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/location")
            .setMethodCallHandler { call, result ->
                if (call.method == "place") {
                    val lat = call.argument<Double>("lat")
                    val lon = call.argument<Double>("lon")
                    if (lat == null || lon == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val name = try {
                            @Suppress("DEPRECATION")
                            val a = android.location.Geocoder(this, java.util.Locale.GERMANY).getFromLocation(lat, lon, 1)?.firstOrNull()
                            a?.locality ?: a?.subAdminArea ?: a?.adminArea
                        } catch (e: Throwable) {
                            null
                        }
                        runOnUiThread { result.success(name) }
                    }.start()
                    return@setMethodCallHandler
                }
                if (call.method != "get") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val maxAgeMin = call.argument<Int>("maxAgeMin")
                fun reply(l: android.location.Location?) {
                    // Zu alte Positionen nicht liefern, wenn der Aufrufer das so will (Wetter).
                    val ok = if (l != null && maxAgeMin != null && System.currentTimeMillis() - l.time > maxAgeMin * 60000L) null else l
                    if (ok == null) {
                        result.success(null)
                    } else {
                        result.success(
                            mapOf(
                                "lat" to ok.latitude,
                                "lon" to ok.longitude,
                                "acc" to ok.accuracy.toDouble(),
                                "time" to ok.time,
                                "age" to ((System.currentTimeMillis() - ok.time) / 60000L).toInt(),
                            )
                        )
                    }
                }
                try {
                    val lm = getSystemService(android.content.Context.LOCATION_SERVICE) as android.location.LocationManager
                    val providers = lm.getProviders(true)
                    var best: android.location.Location? = null
                    for (p in providers) {
                        val l = try { lm.getLastKnownLocation(p) } catch (e: SecurityException) { null }
                        if (l != null && (best == null || l.time > best.time)) best = l
                    }
                    val last = best
                    val fresh = last != null && System.currentTimeMillis() - last.time < 10 * 60 * 1000
                    if (fresh || Build.VERSION.SDK_INT < 30) {
                        reply(last)
                        return@setMethodCallHandler
                    }
                    // Reihenfolge: fused und Netzwerk zuerst (klappt auch drinnen), GPS zuletzt.
                    // Der dritte Versuch (GPS) nur auf Wunsch und mit genauer Standortfreigabe.
                    val gps = call.argument<Boolean>("gps") == true &&
                        checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    val order = listOf("fused", "network", "gps").filter { providers.contains(it) }.take(if (gps) 3 else 2)
                    if (order.isEmpty()) {
                        reply(last)
                        return@setMethodCallHandler
                    }
                    val handler = android.os.Handler(mainLooper)
                    // Ungenauer Treffer: nur behalten, falls GPS nichts Besseres liefert.
                    var coarse: android.location.Location? = null
                    fun attempt(i: Int) {
                        if (i >= order.size) {
                            reply(coarse ?: last)
                            return
                        }
                        var done = false
                        val cancel = android.os.CancellationSignal()
                        val timeout = Runnable {
                            if (!done) {
                                done = true
                                cancel.cancel()
                                attempt(i + 1)
                            }
                        }
                        handler.postDelayed(timeout, if (order[i] == "gps") 20000L else 6000L)
                        try {
                            lm.getCurrentLocation(order[i], cancel, mainExecutor) { loc ->
                                if (!done) {
                                    done = true
                                    handler.removeCallbacks(timeout)
                                    if (loc == null) {
                                        attempt(i + 1)
                                    } else if (gps && order[i] != "gps" && loc.accuracy > 500f && order.contains("gps")) {
                                        coarse = loc
                                        attempt(order.indexOf("gps"))
                                    } else {
                                        reply(loc)
                                    }
                                }
                            }
                        } catch (e: SecurityException) {
                            done = true
                            handler.removeCallbacks(timeout)
                            attempt(i + 1)
                        }
                    }
                    attempt(0)
                } catch (e: Throwable) {
                    result.success(null)
                }
            }
    }

    private fun registerWidgetChannel(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/widget")
        widgetChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeWidgetAction" -> {
                    val a = widgetAction
                    widgetAction = null
                    result.success(a)
                }
                "consumeLaunchAction" -> {
                    val pending = quickNotePending
                    quickNotePending = false
                    result.success(pending)
                }
                "consumeCallNote" -> {
                    val pending = callNotePending
                    callNotePending = false
                    result.success(pending)
                }
                "activeCall" -> result.success(ActiveCallFile.read(applicationContext))
                "updateBirthdays" -> {
                    BirthdayWidget.renderAll(applicationContext)
                    result.success(null)
                }
                "takeBirthdayShown" -> {
                    result.success(FederPopup.birthdayShown == java.time.LocalDate.now().toString())
                    FederPopup.birthdayShown = null
                }
                "setPreview" -> {
                    QuickNoteWidget.setPreview(applicationContext, call.arguments as? ByteArray)
                    result.success(null)
                }
                "setColor" -> {
                    val color = (call.arguments as? Number)?.toInt()
                    if (color != null) QuickNoteWidget.setColor(applicationContext, color)
                    result.success(null)
                }
                "setAgenda" -> {
                    (call.arguments as? String)?.let { AgendaData.save(applicationContext, it) }
                    result.success(null)
                }
                "pendingDone" -> {
                    result.success(org.json.JSONArray(AgendaData.pendingDone(applicationContext, 90_000L)).toString())
                }
                "confirmDone" -> {
                    (call.arguments as? String)?.let { AgendaData.confirmDone(applicationContext, it) }
                    result.success(null)
                }
                "refreshMail" -> {
                    AgendaData.refreshAll(applicationContext)
                    result.success(null)
                }
                "setNews" -> {
                    (call.arguments as? String)?.let { AgendaData.saveNews(applicationContext, it) }
                    result.success(null)
                }
                "clearPreview" -> {
                    QuickNoteWidget.setPreview(applicationContext, null)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun handleWidgetIntent(intent: Intent?) {
        var widgetOpened = false
        if (intent?.action == AgendaData.ACTION_NEW) {
            widgetAction = intent.getStringExtra("what")
            intent.action = null
            widgetOpened = true
        }
        if (intent?.action == AgendaData.ACTION_OPEN_ITEM) {
            widgetAction = intent.getStringExtra("target")
            intent.action = null
            widgetOpened = true
        }
        if (intent?.action == AgendaData.ACTION_OPEN_MAIL) {
            widgetAction = "mail"
            intent.action = null
            widgetOpened = true
        }
        // Läuft Feder schon (z. B. in der Lesestube), muss Dart zur Startseite wechseln und das Ziel öffnen.
        if (widgetOpened) widgetChannel?.invokeMethod("widgetOpen", null)
        if (intent?.action == QuickNoteWidget.ACTION_QUICK_NOTE) {
            quickNotePending = true
            intent.action = null
            widgetChannel?.invokeMethod("quickNote", null)
        }
        if (intent?.action == QuickNoteWidget.ACTION_CALL_NOTE) {
            callNotePending = true
            intent.action = null
            widgetChannel?.invokeMethod("callNote", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (widgetHost.onActivityResult(requestCode, resultCode, data)) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    // Zeitpunkt, seit dem Feder nicht mehr zu sehen ist (0 = sichtbar).
    private var stoppedAt = 0L

    override fun onStop() {
        stoppedAt = SystemClock.elapsedRealtime()
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        stoppedAt = 0L
        FederPopup.foreground = true
        watchdog.onResume()
        launcher.reapplyHide()
        if (musicWanted && musicPlayer?.isPlaying == false) musicPlayer?.start()
    }

    override fun onPause() {
        if (musicPlayer?.isPlaying == true) musicPlayer?.pause()
        watchdog.onPause()
        FederPopup.foreground = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        // Feder: Office-Dateien vor den Plugins abfangen (Adresse der Originaldatei behalten)
        extFile.handle(intent)
        super.onNewIntent(intent)
        handleWidgetIntent(intent)
        // Home-Taste (Feder als Startbildschirm): War Feder im Hintergrund, bleibt alles, wie es war.
        // Erst der Druck in Feder selbst geht zur Startseite (Dart speichert dann offene Editoren).
        // Ein Stopp kurz davor stammt vom Home-Druck selbst und zählt nicht.
        val wasAway = stoppedAt > 0 && SystemClock.elapsedRealtime() - stoppedAt > 1000
        val pinned = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode
        if (intent.hasCategory(Intent.CATEGORY_HOME) && pinned) {
            homeKeyPressed()
        } else if (intent.hasCategory(Intent.CATEGORY_HOME) && !wasAway) {
            launcher.homePressed()
        }
        launcher.reapplyHide()
    }

    override fun onDestroy() {
        gameVoice.shutdown()
        musicPlayer?.release()
        musicPlayer = null
        watchdog.dispose()
        launcher.dispose()
        widgetHost.dispose()
        secondScreen.dispose()
        bigVideo.dispose()
        super.onDestroy()
    }

    private fun registerPhotoChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/photos")
            .setMethodCallHandler { call, result ->
                if (call.method != "pick" && call.method != "video") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (photoResult != null) {
                    result.error("busy", "Auswahl läuft bereits", null)
                    return@setMethodCallHandler
                }
                if (call.method == "video") {
                    // Kurzes Video (Tagebuch): Systemkamera, Standard Frontkamera, Länge begrenzt.
                    val dir = File(cacheDir, "camera").apply { mkdirs() }
                    val file = File(dir, "vid_${System.nanoTime()}.mp4")
                    videoFile = file
                    val uri = FileProvider.getUriForFile(this, "$packageName.federprovider", file)
                    val vintent = Intent(MediaStore.ACTION_VIDEO_CAPTURE)
                        .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                        .putExtra(MediaStore.EXTRA_DURATION_LIMIT, call.argument<Int>("maxSeconds") ?: 120)
                        .putExtra(MediaStore.EXTRA_VIDEO_QUALITY, 1)
                        .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    if (call.argument<Boolean>("front") != false) preferFrontCamera(vintent)
                    try {
                        photoResult = result
                        photoLauncher.launch(vintent)
                    } catch (e: ActivityNotFoundException) {
                        photoResult = null
                        videoFile = null
                        result.error("not_installed", "Keine Kamera-App gefunden", null)
                    } catch (e: SecurityException) {
                        photoResult = null
                        videoFile = null
                        result.error("not_installed", "Kamera nicht erreichbar", null)
                    }
                    return@setMethodCallHandler
                }
                val source = call.argument<String>("source") ?: "system"
                photoMaxSize = call.argument<Int>("maxSize") ?: 2048
                val pkg = when (source) {
                    "google" -> "com.google.android.apps.photos"
                    "ente" -> "io.ente.photos"
                    else -> null
                }
                val intent = if (source == "camera") {
                    val dir = File(cacheDir, "camera").apply { mkdirs() }
                    val file = File(dir, "cam_${System.nanoTime()}.jpg")
                    cameraFile = file
                    val uri = FileProvider.getUriForFile(this, "$packageName.federprovider", file)
                    val cam = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                        .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                        .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    if (call.argument<Boolean>("front") == true) preferFrontCamera(cam)
                    cam
                } else if (source == "system" && Build.VERSION.SDK_INT >= 33) {
                    Intent(MediaStore.ACTION_PICK_IMAGES).putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, 30)
                } else {
                    Intent(Intent.ACTION_GET_CONTENT)
                        .setType("image/*")
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                }
                if (pkg != null) intent.setPackage(pkg)
                try {
                    photoResult = result
                    photoLauncher.launch(intent)
                } catch (e: ActivityNotFoundException) {
                    photoResult = null
                    result.error("not_installed", "App nicht gefunden oder ohne Bildauswahl", null)
                } catch (e: SecurityException) {
                    photoResult = null
                    result.error("not_installed", "App nicht erreichbar", null)
                }
            }
    }

    // Bittet die Kamera-App, mit der Frontkamera (Selfie) zu starten. Die Hersteller kennen
    // verschiedene Extras; unbekannte werden ignoriert. Umschalten bleibt in der Kamera-App möglich.
    private fun preferFrontCamera(intent: Intent) {
        intent.putExtra("android.intent.extras.CAMERA_FACING", 1)
        intent.putExtra("android.intent.extras.LENS_FACING_FRONT", 1)
        intent.putExtra("android.intent.extra.USE_FRONT_CAMERA", true)
        intent.putExtra("com.google.assistant.extra.USE_FRONT_CAMERA", true)
    }

    private fun handlePhotoResult(result: MethodChannel.Result, code: Int, data: Intent?) {
        val vid = videoFile
        videoFile = null
        if (vid != null) {
            if (code == Activity.RESULT_OK && vid.exists() && vid.length() > 0L) {
                result.success(vid.absolutePath)
            } else {
                vid.delete()
                result.success(null)
            }
            return
        }
        val camFile = cameraFile
        cameraFile = null
        if (camFile != null) {
            if (code != Activity.RESULT_OK || !camFile.exists() || camFile.length() == 0L) {
                camFile.delete()
                result.success(emptyList<Map<String, Any>>())
                return
            }
            Thread {
                val out = ArrayList<Map<String, Any>>()
                try {
                    val item = decodePhoto(Uri.fromFile(camFile), photoMaxSize)
                    if (item != null) out.add(item)
                } catch (e: Throwable) {}
                camFile.delete()
                runOnUiThread { result.success(out) }
            }.start()
            return
        }
        if (code != Activity.RESULT_OK || data == null) {
            result.success(emptyList<Map<String, Any>>())
            return
        }
        val uris = ArrayList<Uri>()
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
        } else if (data.data != null) {
            uris.add(data.data!!)
        }
        Thread {
            val out = ArrayList<Map<String, Any>>()
            for (uri in uris) {
                try {
                    val item = decodePhoto(uri, photoMaxSize)
                    if (item != null) out.add(item)
                } catch (e: Throwable) {
                    // einzelnes Bild überspringen
                }
            }
            runOnUiThread { result.success(out) }
        }.start()
    }

    // Verkleinert mit Sample-Size (schnell), dreht nach EXIF und schreibt JPEG (oder PNG bei Transparenz).
    private fun decodePhoto(uri: Uri, maxSize: Int): Map<String, Any>? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSize) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, opts)
        } ?: return null

        var orientation = ExifInterface.ORIENTATION_NORMAL
        try {
            contentResolver.openInputStream(uri)?.use {
                orientation = ExifInterface(it).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL
                )
            }
        } catch (e: Throwable) {}

        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { matrix.postRotate(90f); matrix.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_TRANSVERSE -> { matrix.postRotate(270f); matrix.postScale(-1f, 1f) }
        }
        val longest = maxOf(decoded.width, decoded.height)
        if (longest > maxSize) {
            val f = maxSize.toFloat() / longest
            matrix.postScale(f, f)
        }
        val bmp = if (matrix.isIdentity) decoded
            else Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)

        val mime = contentResolver.getType(uri) ?: ""
        val png = bmp.hasAlpha() && (mime.contains("png") || mime.contains("webp") || mime.contains("gif"))
        val file = File(cacheDir, "feder_photo_${System.nanoTime()}.${if (png) "png" else "jpg"}")
        FileOutputStream(file).use {
            if (png) bmp.compress(Bitmap.CompressFormat.PNG, 100, it)
            else bmp.compress(Bitmap.CompressFormat.JPEG, 90, it)
        }
        return mapOf(
            "path" to file.absolutePath,
            "width" to bmp.width,
            "height" to bmp.height,
            "ext" to if (png) ".png" else ".jpg",
        )
    }

    // Feder-Verschlüsselung: Argon2id nativ (Java) statt reinem Dart (20+ Minuten).
    private fun registerCryptoChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.luckykvd.feder/crypto")
            .setMethodCallHandler { call, result ->
                if (call.method == "argon2id") {
                    val password = call.argument<ByteArray>("password")
                    val salt = call.argument<ByteArray>("salt")
                    val memoryKiB = call.argument<Int>("memoryKiB")
                    val iterations = call.argument<Int>("iterations")
                    val parallelism = call.argument<Int>("parallelism")
                    val length = call.argument<Int>("length")
                    if (password == null || salt == null || memoryKiB == null ||
                        iterations == null || parallelism == null || length == null) {
                        result.error("bad_args", "Argon2id: fehlende Argumente", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val params = Argon2Parameters.Builder(Argon2Parameters.ARGON2_id)
                                .withVersion(Argon2Parameters.ARGON2_VERSION_13)
                                .withIterations(iterations)
                                .withMemoryAsKB(memoryKiB)
                                .withParallelism(parallelism)
                                .withSalt(salt)
                                .build()
                            val generator = Argon2BytesGenerator()
                            generator.init(params)
                            val out = ByteArray(length)
                            generator.generateBytes(password, out)
                            runOnUiThread { result.success(out) }
                        } catch (e: Throwable) {
                            runOnUiThread { result.error("argon2_failed", e.toString(), null) }
                        }
                    }.start()
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent.getIntExtra("org.chromium.chrome.extra.TASK_ID", -1) == this.taskId) {
            this.finish()
            intent.addFlags(FLAG_ACTIVITY_NEW_TASK);
            startActivity(intent);
        }
        extFile.handle(intent)
        super.onCreate(savedInstanceState)
        handleWidgetIntent(intent)

        // Feder als Startbildschirm: „Zurück“ darf die App nie beenden. Ab Android 13 meldet Flutter dem System auf der
        // Startseite „nichts zu tun“, und Android schließt die Aktivität, ohne Dart zu fragen. Darum fangen wir hier ab,
        // geben Flutter die Taste (Seiten/Dialoge schließen sich wie gewohnt) und verschlucken sie, wenn nichts übrig ist.
        onBackPressedDispatcher.addCallback(this, object : androidx.activity.OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val engine = flutterEngine
                if (launcher.isDefaultHome() && engine != null) {
                    engine.navigationChannel.popRoute()
                } else {
                    isEnabled = false
                    onBackPressedDispatcher.onBackPressed()
                    isEnabled = true
                }
            }
        })

        WindowCompat.setDecorFitsSystemWindows(window, false)

        val windowInsetsController = WindowCompat.getInsetsController(window, window.decorView)
        windowInsetsController.isAppearanceLightNavigationBars = true
    }
}
