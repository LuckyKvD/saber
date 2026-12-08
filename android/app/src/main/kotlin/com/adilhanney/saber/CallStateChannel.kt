package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telecom.TelecomManager
import android.telephony.PhoneStateListener
import android.telephony.TelephonyCallback
import android.telephony.TelephonyManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Feder-Telefon: Anrufstatus (klingelt / im Gespräch / frei) melden sowie Anruf annehmen
 * und auflegen. Ohne Standard-Telefon-Rolle: nur mit READ_PHONE_STATE und ANSWER_PHONE_CALLS,
 * eigene Anrufoberfläche (Halten, Stumm, Lautsprecher) gibt es dadurch nicht.
 */
class CallStateChannel(private val activity: Activity) {
    companion object {
        const val PERMISSION_CODE = 4714
        private val PERMS = arrayOf(Manifest.permission.READ_PHONE_STATE, Manifest.permission.ANSWER_PHONE_CALLS)
    }

    private lateinit var channel: MethodChannel
    private var permResult: MethodChannel.Result? = null
    private var listening = false
    private var last = TelephonyManager.CALL_STATE_IDLE
    private var legacy: Any? = null
    private var modern: Any? = null

    private fun granted() = PERMS.all { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    private fun tm() = activity.getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager

    private fun emit(state: Int) {
        last = state
        activity.runOnUiThread { channel.invokeMethod("state", state) }
    }

    @Suppress("DEPRECATION")
    private fun listen() {
        if (listening || !granted()) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val cb = object : TelephonyCallback(), TelephonyCallback.CallStateListener {
                    override fun onCallStateChanged(state: Int) = emit(state)
                }
                modern = cb
                tm().registerTelephonyCallback(activity.mainExecutor, cb)
            } else {
                val l = object : PhoneStateListener() {
                    override fun onCallStateChanged(state: Int, phoneNumber: String?) = emit(state)
                }
                legacy = l
                tm().listen(l, PhoneStateListener.LISTEN_CALL_STATE)
            }
            listening = true
        } catch (_: Throwable) {
        }
    }

    fun onPermission(grantResults: IntArray) {
        val ok = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        if (ok) listen()
        permResult?.success(ok)
        permResult = null
    }

    fun register(engine: FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/callstate")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val ask = call.argument<Boolean>("ask") ?: false
                    if (granted()) {
                        listen()
                        result.success(true)
                    } else if (ask && permResult == null) {
                        permResult = result
                        activity.requestPermissions(PERMS, PERMISSION_CODE)
                    } else {
                        result.success(false)
                    }
                }
                "state" -> {
                    // Echten Zustand vom Telefon lesen; die zuletzt gemeldete Zahl kann veraltet sein
                    // (z. B. wenn Android das Ende des Gesprächs nicht mehr zugestellt hat).
                    val live = try {
                        if (granted()) {
                            @Suppress("DEPRECATION")
                            tm().callState
                        } else last
                    } catch (_: Throwable) {
                        last
                    }
                    last = live
                    result.success(live)
                }
                "answer" -> result.success(
                    try {
                        if (granted()) {
                            (activity.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).acceptRingingCall()
                            true
                        } else false
                    } catch (_: Throwable) {
                        false
                    },
                )
                "hangup" -> result.success(
                    try {
                        // endCall gibt es ab API 28; beendet auch einen klingelnden Anruf (= ablehnen).
                        if (granted() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            (activity.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).endCall()
                        } else false
                    } catch (_: Throwable) {
                        false
                    },
                )
                else -> result.notImplemented()
            }
        }
    }
}
