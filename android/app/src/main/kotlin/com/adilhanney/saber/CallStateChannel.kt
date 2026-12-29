package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.app.role.RoleManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.BlockedNumberContract
import android.provider.Settings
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
        const val ROLE_CODE = 4717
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


    /** Hat Feder die Rolle „Telefon“ (Standard-Telefon-App)? */
    private fun roleHeld(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            activity.getSystemService(RoleManager::class.java).isRoleHeld(RoleManager.ROLE_DIALER)
        } else {
            (activity.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).defaultDialerPackage == activity.packageName
        }
    } catch (_: Throwable) {
        false
    }

    /** Fragt Android, ob Feder die Telefon-App werden darf. Antwort: held, asked, unavailable oder error. */
    private fun requestRole(): String = try {
        if (roleHeld()) {
            "held"
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val rm = activity.getSystemService(RoleManager::class.java)
            if (!rm.isRoleAvailable(RoleManager.ROLE_DIALER)) {
                "unavailable"
            } else {
                @Suppress("DEPRECATION")
                activity.startActivityForResult(rm.createRequestRoleIntent(RoleManager.ROLE_DIALER), ROLE_CODE)
                "asked"
            }
        } else {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(
                Intent(TelecomManager.ACTION_CHANGE_DEFAULT_DIALER)
                    .putExtra(TelecomManager.EXTRA_CHANGE_DEFAULT_DIALER_PACKAGE_NAME, activity.packageName),
                ROLE_CODE,
            )
            "asked"
        }
    } catch (_: Throwable) {
        "error"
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
                "overlayAllowed" -> result.success(
                    try {
                        Settings.canDrawOverlays(activity)
                    } catch (_: Throwable) {
                        false
                    },
                )
                "openOverlaySettings" -> result.success(
                    try {
                        activity.startActivity(
                            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, android.net.Uri.parse("package:" + activity.packageName)),
                        )
                        true
                    } catch (_: Throwable) {
                        false
                    },
                )
                "roleHeld" -> result.success(roleHeld())
                "requestRole" -> result.success(requestRole())
                "blockNumber" -> result.success(
                    try {
                        val number = call.argument<String>("number").orEmpty().trim()
                        if (number.isNotEmpty() && BlockedNumberContract.canCurrentUserBlockNumbers(activity)) {
                            val values = ContentValues()
                            values.put(BlockedNumberContract.BlockedNumbers.COLUMN_ORIGINAL_NUMBER, number)
                            activity.contentResolver.insert(BlockedNumberContract.BlockedNumbers.CONTENT_URI, values) != null
                        } else false
                    } catch (_: Throwable) {
                        false
                    },
                )
                "replies" -> result.success(RejectReplies.load(activity))
                "hiddenCalls" -> result.success(HiddenCalls.accept(activity))
                "setHiddenCalls" -> result.success(HiddenCalls.setAccept(activity, call.argument<Boolean>("accept") != false))
                "setReplies" -> result.success(RejectReplies.save(activity, call.argument<List<String>>("texts").orEmpty()))
                "openBlockedNumbers" -> result.success(
                    try {
                        val telecom = activity.getSystemService(Context.TELECOM_SERVICE) as TelecomManager
                        @Suppress("DEPRECATION")
                        activity.startActivityForResult(telecom.createManageBlockedNumbersIntent(), 4718)
                        true
                    } catch (_: Throwable) {
                        false
                    },
                )
                "openCallSettings" -> result.success(
                    try {
                        activity.startActivity(Intent(TelecomManager.ACTION_SHOW_CALL_SETTINGS))
                        true
                    } catch (_: Throwable) {
                        false
                    },
                )
                "openDefaultApps" -> result.success(
                    try {
                        activity.startActivity(Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS))
                        true
                    } catch (_: Throwable) {
                        false
                    },
                )
                else -> result.notImplemented()
            }
        }
    }
}
