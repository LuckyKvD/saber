package com.adilhanney.saber

import android.app.Activity
import android.app.ActivityManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Feder Akku-Check: liest, wie Android Feder im Hintergrund behandelt (Akku-Optimierung,
 * Einschränkung, Standby-Gruppe) und öffnet die passenden Systemseiten. Den Akkuverbrauch
 * von Feder selbst kann eine App nicht auslesen; den zeigt nur Android unter "Akku".
 */
class BatteryChannel(private val activity: Activity) {
    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/battery")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "status" -> result.success(status())
                        "openOptimization" -> {
                            open(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            result.success(null)
                        }
                        "openUsage" -> {
                            open(Intent(Intent.ACTION_POWER_USAGE_SUMMARY))
                            result.success(null)
                        }
                        "openAppDetails" -> {
                            open(
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                    .setData(Uri.parse("package:" + activity.packageName))
                            )
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("battery", e.toString(), null)
                }
            }
    }

    private fun open(i: Intent) {
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        activity.startActivity(i)
    }

    private fun status(): Map<String, Any?> {
        val pm = activity.getSystemService(Context.POWER_SERVICE) as PowerManager
        val am = activity.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        var bucket: Int? = null
        if (Build.VERSION.SDK_INT >= 28) {
            try {
                val um = activity.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
                bucket = um.appStandbyBucket
            } catch (e: Throwable) {
            }
        }
        return mapOf(
            "ignoring" to pm.isIgnoringBatteryOptimizations(activity.packageName),
            "powerSave" to pm.isPowerSaveMode,
            "restricted" to (if (Build.VERSION.SDK_INT >= 28) am.isBackgroundRestricted else false),
            "bucket" to bucket,
            "sdk" to Build.VERSION.SDK_INT
        )
    }
}
