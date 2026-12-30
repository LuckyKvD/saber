package com.adilhanney.saber

import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.runBlocking

/**
 * Brücke zu den Feder-Einstellungen für das Schrittewidget: Status, Berechtigung anfragen, Quellen und Ziel
 * speichern, sofort neu lesen. Nur Schritte, nur lesen, nur auf diesem Gerät.
 */
class HealthChannel(private val activity: ComponentActivity) {
    private val ui = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null

    private val permLauncher = activity.registerForActivityResult(PermissionController.createRequestPermissionResultContract()) {
        val r = pending
        pending = null
        if (r != null) work(r) { snapshot(true) }
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/health").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "status" -> work(result) { snapshot(true) }
                    "request" -> {
                        if (HealthSteps.sdkStatus(activity) != HealthConnectClient.SDK_AVAILABLE) {
                            work(result) { snapshot(false) }
                        } else {
                            pending?.success(null)
                            pending = result
                            permLauncher.launch(HealthSteps.wantedPermissions())
                        }
                    }
                    "moveRequest" -> {
                        if (HealthSteps.sdkStatus(activity) != HealthConnectClient.SDK_AVAILABLE) {
                            work(result) { snapshot(false) }
                        } else {
                            pending?.success(null)
                            pending = result
                            permLauncher.launch(HealthSteps.wantedPermissions() + HealthDays.extraPermissions + HealthDays.PERM_HISTORY)
                        }
                    }
                    "moveDays" -> {
                        val days = call.argument<Int>("days") ?: 3
                        val back = call.argument<Int>("back") ?: 0
                        work(result) { runBlocking { HealthDays.read(activity, days, back) } }
                    }
                    "bpRecent" -> work(result) { mapOf("list" to runBlocking { HealthSteps.recentPressure(activity) }) }
                    "ranking" -> {
                        HealthSteps.saveRanking(activity, call.argument<List<String>>("apps") ?: emptyList())
                        work(result) { snapshot(true) }
                    }
                    "renderWidget" -> {
                        StepsWidget.renderAll(activity)
                        result.success(null)
                    }
                    "config" -> {
                        val goal = call.argument<Int>("goal") ?: HealthSteps.DEFAULT_GOAL
                        val mode = call.argument<String>("mode") ?: "max"
                        val sources = (call.argument<List<String>>("sources") ?: emptyList()).toSet()
                        HealthSteps.saveConfig(activity, goal, mode, sources)
                        work(result) { snapshot(true) }
                    }
                    "openHealthConnect" -> {
                        try {
                            activity.startActivity(Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS))
                        } catch (_: Throwable) {
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("health", e.toString(), null)
            }
        }
    }

    private fun snapshot(read: Boolean): Map<String, Any?> {
        val s = if (read) runBlocking { HealthSteps.refresh(activity) } else HealthSteps.Snapshot(
            HealthSteps.sdkStatus(activity), false, false, emptyList(), 0, "nohc",
        )
        StepsWidget.renderAll(activity)
        StepsWidget.schedule(activity)
        val vit: Map<String, Any?> = if (read) runBlocking { HealthSteps.vitals(activity) } else emptyMap()
        return mapOf(
            "vitals" to vit,
            "sdk" to s.sdk,
            "granted" to s.granted,
            "background" to s.background,
            "state" to s.state,
            "total" to s.total,
            "goal" to HealthSteps.goal(activity),
            "mode" to HealthSteps.mode(activity),
            "selected" to HealthSteps.selected(activity).toList(),
            "sources" to s.sources.map { mapOf("pkg" to it.pkg, "label" to it.label, "steps" to it.steps) },
        )
    }

    private fun work(result: MethodChannel.Result, block: () -> Map<String, Any?>) {
        Thread {
            val out = try {
                block()
            } catch (e: Throwable) {
                null
            }
            ui.post { if (out != null) result.success(out) else result.error("health", "Lesen fehlgeschlagen", null) }
        }.start()
    }
}
