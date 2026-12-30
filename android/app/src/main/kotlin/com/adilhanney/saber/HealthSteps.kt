package com.adilhanney.saber

import android.content.Context
import android.os.Build
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * Tagesschritte aus Health Connect für das Feder-Schrittewidget. Feder liest nur (READ_STEPS), nur auf diesem
 * Gerät, und schickt nichts weg. Wie in der Health-Widgets-App wählst du die Quellen (die Apps, die Schritte in
 * Health Connect schreiben, z. B. Uhren-App oder Samsung Health) und den Modus: höchster Wert, Durchschnitt,
 * Summe oder niedrigster Wert. Ohne Auswahl zählen alle gefundenen Quellen.
 * Zahlen und Einstellungen liegen in den privaten Einstellungen der App (kein Netz, keine Protokolle).
 */
object HealthSteps {
    const val PREFS = "feder_steps"
    const val PERM_STEPS = "android.permission.health.READ_STEPS"
    const val PERM_PRESSURE = "android.permission.health.READ_BLOOD_PRESSURE"
    const val PERM_HEART = "android.permission.health.READ_HEART_RATE"
    const val PERM_OXYGEN = "android.permission.health.READ_OXYGEN_SATURATION"
    const val PERM_BACKGROUND = "android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND"
    const val DEFAULT_GOAL = 10000

    class Source(val pkg: String, val label: String, val steps: Long)

    class Snapshot(
        val sdk: Int,
        val granted: Boolean,
        val background: Boolean,
        val sources: List<Source>,
        val total: Long,
        val state: String, // ok, nohc, perm, err
    )

    fun goal(ctx: Context): Int = prefs(ctx).getInt("goal", DEFAULT_GOAL).coerceIn(500, 100000)

    fun mode(ctx: Context): String = prefs(ctx).getString("mode", "max") ?: "max"

    fun selected(ctx: Context): Set<String> = prefs(ctx).getStringSet("sources", emptySet()) ?: emptySet()

    /** Rangfolge der Apps aus „Bewegung → Quellen“: die erste mit Werten zählt. */
    fun ranking(ctx: Context): List<String> = (prefs(ctx).getString("ranking", "") ?: "").split(',').filter { it.isNotEmpty() }

    fun saveRanking(ctx: Context, apps: List<String>) {
        prefs(ctx).edit().putString("ranking", apps.joinToString(",")).apply()
    }

    fun saveConfig(ctx: Context, goal: Int, mode: String, sources: Set<String>) {
        prefs(ctx).edit()
            .putInt("goal", goal.coerceIn(500, 100000))
            .putString("mode", if (mode in setOf("max", "avg", "sum", "min")) mode else "max")
            .putStringSet("sources", HashSet(sources))
            .apply()
    }

    /** Zuletzt gelesene Schritte von heute (0, wenn der Wert von einem anderen Tag stammt). */
    fun storedTotal(ctx: Context): Long {
        val p = prefs(ctx)
        return if (p.getString("date", "") == LocalDate.now().toString()) p.getLong("total", 0L) else 0L
    }

    fun storedState(ctx: Context): String = prefs(ctx).getString("state", "") ?: ""

    private fun prefs(ctx: Context) = ctx.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun client(ctx: Context): HealthConnectClient? =
        if (HealthConnectClient.getSdkStatus(ctx) == HealthConnectClient.SDK_AVAILABLE) HealthConnectClient.getOrCreate(ctx) else null

    fun sdkStatus(ctx: Context): Int = HealthConnectClient.getSdkStatus(ctx)

    /** Berechtigungen, um die Feder fragt: Schritte, ab Android 14 zusätzlich Lesen im Hintergrund (fürs Widget). */
    fun wantedPermissions(): Set<String> =
        if (Build.VERSION.SDK_INT >= 34) setOf(PERM_STEPS, PERM_PRESSURE, PERM_HEART, PERM_OXYGEN, PERM_BACKGROUND)
        else setOf(PERM_STEPS, PERM_PRESSURE, PERM_HEART, PERM_OXYGEN)

    suspend fun granted(ctx: Context): Set<String> {
        val c = client(ctx) ?: return emptySet()
        return c.permissionController.getGrantedPermissions()
    }

    private fun label(ctx: Context, pkg: String): String = try {
        val pm = ctx.packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    } catch (_: Throwable) {
        pkg
    }

    /**
     * Liest die Schritte von heute je Quelle, rechnet nach Modus zusammen und merkt sich das Ergebnis.
     * Findet auch Quellen der letzten sieben Tage, damit die Auswahl in den Einstellungen vollständig ist.
     */
    suspend fun refresh(ctx: Context): Snapshot {
        val app = ctx.applicationContext
        val sdk = sdkStatus(app)
        val c = client(app)
        if (c == null) {
            prefs(app).edit().putString("state", "nohc").apply()
            return Snapshot(sdk, false, false, emptyList(), 0, "nohc")
        }
        return try {
            val perms = c.permissionController.getGrantedPermissions()
            val ok = PERM_STEPS in perms
            val bg = PERM_BACKGROUND in perms
            if (!ok) {
                prefs(app).edit().putString("state", "perm").apply()
                return Snapshot(sdk, false, bg, emptyList(), 0, "perm")
            }
            val zone = ZoneId.systemDefault()
            val today = LocalDate.now(zone)
            val start = today.atStartOfDay(zone).toInstant()
            val now = Instant.now()
            val weekStart = today.minusDays(6).atStartOfDay(zone).toInstant()
            val found = LinkedHashSet<String>()
            var token: String? = null
            var pages = 0
            do {
                val resp = c.readRecords(
                    ReadRecordsRequest(
                        StepsRecord::class,
                        TimeRangeFilter.between(weekStart, now),
                        pageSize = 1000,
                        pageToken = token,
                    )
                )
                for (r in resp.records) found.add(r.metadata.dataOrigin.packageName)
                token = resp.pageToken
                pages++
            } while (token != null && token.isNotEmpty() && pages < 20)
            val chosen = selected(app)
            val all = LinkedHashSet<String>(found).also { it.addAll(chosen) }.also { it.addAll(ranking(app)) }
            val list = ArrayList<Source>()
            for (pkg in all) {
                val n = c.aggregate(
                    AggregateRequest(
                        setOf(StepsRecord.COUNT_TOTAL),
                        TimeRangeFilter.between(start, now),
                        setOf(DataOrigin(pkg)),
                    )
                )[StepsRecord.COUNT_TOTAL] ?: 0L
                list.add(Source(pkg, label(app, pkg), n))
            }
            val used = if (chosen.isEmpty()) list else list.filter { it.pkg in chosen }
            val ranked = ranking(app).firstNotNullOfOrNull { pkg -> list.firstOrNull { it.pkg == pkg && it.steps > 0 } }
            val total = ranked?.steps ?: combine(used.map { it.steps }, mode(app))
            prefs(app).edit()
                .putString("date", today.toString())
                .putLong("total", total)
                .putLong("updated", System.currentTimeMillis())
                .putString("state", "ok")
                .apply()
            Snapshot(sdk, true, bg, list, total, "ok")
        } catch (e: SecurityException) {
            prefs(app).edit().putString("state", "perm").apply()
            Snapshot(sdk, false, false, emptyList(), 0, "perm")
        } catch (e: Throwable) {
            prefs(app).edit().putString("state", "err").apply()
            Snapshot(sdk, true, false, emptyList(), 0, "err")
        }
    }

    /**
     * Weitere Werte für das Gesundheits-Widget der Startseite: letzter Blutdruck und letzter Blutsauerstoff
     * (letzte 7 Tage) und durchschnittlicher Puls von heute. Nur, was erlaubt und vorhanden ist; sonst fehlt der Schlüssel.
     * Nichts wird gespeichert oder protokolliert.
     */
    /** Die letzten [count] Blutdruck-Messungen der letzten 30 Tage, alt nach neu (nur lesend, nur Anzeige). */
    suspend fun recentPressure(ctx: Context, count: Int = 10): List<Map<String, Any>> {
        val c = client(ctx.applicationContext) ?: return emptyList()
        return try {
            if (PERM_PRESSURE !in c.permissionController.getGrantedPermissions()) return emptyList()
            val now = Instant.now()
            val from = now.minusSeconds(30L * 24 * 3600)
            c.readRecords(
                ReadRecordsRequest(BloodPressureRecord::class, TimeRangeFilter.between(from, now), ascendingOrder = false, pageSize = count)
            ).records.take(count).map {
                mapOf<String, Any>(
                    "at" to it.time.toEpochMilli(),
                    "sys" to Math.round(it.systolic.inMillimetersOfMercury).toInt(),
                    "dia" to Math.round(it.diastolic.inMillimetersOfMercury).toInt(),
                )
            }.reversed()
        } catch (_: Throwable) {
            emptyList()
        }
    }

    suspend fun vitals(ctx: Context): Map<String, Any?> {
        val c = client(ctx.applicationContext) ?: return emptyMap()
        val out = HashMap<String, Any?>()
        try {
            val perms = c.permissionController.getGrantedPermissions()
            val zone = ZoneId.systemDefault()
            val today = LocalDate.now(zone)
            val start = today.atStartOfDay(zone).toInstant()
            val now = Instant.now()
            val weekStart = today.minusDays(6).atStartOfDay(zone).toInstant()
            if (PERM_PRESSURE in perms) {
                try {
                    val r = c.readRecords(
                        ReadRecordsRequest(BloodPressureRecord::class, TimeRangeFilter.between(weekStart, now), ascendingOrder = false, pageSize = 1)
                    ).records.firstOrNull()
                    if (r != null) {
                        out["sys"] = Math.round(r.systolic.inMillimetersOfMercury).toInt()
                        out["dia"] = Math.round(r.diastolic.inMillimetersOfMercury).toInt()
                        out["bpAt"] = r.time.toEpochMilli()
                    }
                } catch (_: Throwable) {
                }
            }
            if (PERM_OXYGEN in perms) {
                try {
                    val r = c.readRecords(
                        ReadRecordsRequest(OxygenSaturationRecord::class, TimeRangeFilter.between(weekStart, now), ascendingOrder = false, pageSize = 1)
                    ).records.firstOrNull()
                    if (r != null) {
                        out["spo2"] = r.percentage.value
                        out["spo2At"] = r.time.toEpochMilli()
                    }
                } catch (_: Throwable) {
                }
            }
            if (PERM_HEART in perms) {
                try {
                    val avg = c.aggregate(
                        AggregateRequest(setOf(HeartRateRecord.BPM_AVG), TimeRangeFilter.between(start, now))
                    )[HeartRateRecord.BPM_AVG]
                    if (avg != null) out["pulse"] = avg
                } catch (_: Throwable) {
                }
            }
        } catch (_: Throwable) {
        }
        return out
    }

    fun combine(values: List<Long>, mode: String): Long {
        if (values.isEmpty()) return 0L
        return when (mode) {
            "sum" -> values.sum()
            "avg" -> values.sum() / values.size
            "min" -> values.min()
            else -> values.max()
        }
    }
}
