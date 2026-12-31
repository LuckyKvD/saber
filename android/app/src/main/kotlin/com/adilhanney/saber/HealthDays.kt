package com.adilhanney.saber

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.BasalMetabolicRateRecord
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.BodyTemperatureRecord
import androidx.health.connect.client.records.BodyWaterMassRecord
import androidx.health.connect.client.records.BoneMassRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.RespiratoryRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.Vo2MaxRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.LeanBodyMassRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.reflect.KClass
import org.json.JSONObject

/**
 * Tageswerte für „Bewegung“: je Tag und schreibender App, nur lesen. Werte verschiedener Apps werden nie
 * zusammengezählt; welche Quelle gilt, entscheidet Feder in Dart. Es wird nichts protokolliert.
 */
object HealthDays {
    private const val P = "android.permission.health."

    val extraPermissions: Set<String> = setOf(
        "READ_EXERCISE", "READ_DISTANCE", "READ_SLEEP", "READ_WEIGHT", "READ_BODY_FAT",
        "READ_LEAN_BODY_MASS", "READ_BONE_MASS", "READ_HEART_RATE_VARIABILITY", "READ_VO2_MAX", "READ_RESTING_HEART_RATE", "READ_RESPIRATORY_RATE", "READ_BODY_WATER_MASS", "READ_BASAL_METABOLIC_RATE", "READ_BODY_TEMPERATURE",
    ).map { P + it }.toSet()

    /** Werte, die älter sind als 30 Tage vor der ersten Freigabe. */
    const val PERM_HISTORY = P + "READ_HEALTH_DATA_HISTORY"

    private val walkTypes = setOf(
        ExerciseSessionRecord.EXERCISE_TYPE_WALKING,
        ExerciseSessionRecord.EXERCISE_TYPE_HIKING,
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING,
    )

    private val sportNames = mapOf(
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING to "Radfahren",
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING_STATIONARY to "Ergometer",
        ExerciseSessionRecord.EXERCISE_TYPE_ELLIPTICAL to "Crosstrainer",
        ExerciseSessionRecord.EXERCISE_TYPE_WALKING to "Gehen",
        ExerciseSessionRecord.EXERCISE_TYPE_HIKING to "Wandern",
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING to "Laufen",
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING_TREADMILL to "Laufband",
        ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_POOL to "Schwimmen",
        ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_OPEN_WATER to "Schwimmen im Freien",
        ExerciseSessionRecord.EXERCISE_TYPE_ROWING_MACHINE to "Rudergerät",
        ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING to "Krafttraining",
        ExerciseSessionRecord.EXERCISE_TYPE_WEIGHTLIFTING to "Gewichtheben",
        ExerciseSessionRecord.EXERCISE_TYPE_HIGH_INTENSITY_INTERVAL_TRAINING to "Intervalltraining",
        ExerciseSessionRecord.EXERCISE_TYPE_YOGA to "Yoga",
        ExerciseSessionRecord.EXERCISE_TYPE_PILATES to "Pilates",
        ExerciseSessionRecord.EXERCISE_TYPE_STRETCHING to "Dehnen",
        ExerciseSessionRecord.EXERCISE_TYPE_DANCING to "Tanzen",
        ExerciseSessionRecord.EXERCISE_TYPE_GOLF to "Golf",
        ExerciseSessionRecord.EXERCISE_TYPE_TENNIS to "Tennis",
        ExerciseSessionRecord.EXERCISE_TYPE_STAIR_CLIMBING to "Treppensteigen",
    )

    private class Out(val zone: ZoneId) {
        val rows = ArrayList<Map<String, Any?>>()
        fun add(day: LocalDate, type: String, app: String, value: Any) {
            rows.add(mapOf("d" to day.toString(), "t" to type, "a" to app, "v" to value))
        }

        fun day(t: Instant): LocalDate = t.atZone(zone).toLocalDate()
        fun minute(t: Instant): Int = t.atZone(zone).let { it.hour * 60 + it.minute }
    }

    private suspend fun <T : Record> all(c: HealthConnectClient, type: KClass<T>, from: Instant, to: Instant): List<T> {
        val out = ArrayList<T>()
        var token: String? = null
        var pages = 0
        do {
            val r = c.readRecords(ReadRecordsRequest(type, TimeRangeFilter.between(from, to), pageSize = 1000, pageToken = token))
            out.addAll(r.records)
            token = r.pageToken
            pages++
        } while (!token.isNullOrEmpty() && pages < 30)
        return out
    }

    private suspend fun part(block: suspend () -> Unit) {
        try {
            block()
        } catch (_: Throwable) {
        }
    }

    /** Letzter Wert je Tag und App. */
    private fun <T> latest(out: Out, type: String, list: List<T>, time: (T) -> Instant, app: (T) -> String, value: (T) -> Any) {
        for ((key, items) in list.groupBy { out.day(time(it)) to app(it) }) {
            out.add(key.first, type, key.second, value(items.maxBy { time(it) }))
        }
    }

    /**
     * Für den Hintergrundlauf: die letzten drei Tage in eine Datei im nicht gesicherten App-Speicher legen.
     * Feder übernimmt sie beim nächsten Lauf oder Öffnen in den verschlüsselten Stand und löscht die Datei.
     */
    suspend fun writePending(ctx: Context) {
        val result = read(ctx, 3)
        if (result["state"] != "ok") return
        val tmp = File(ctx.noBackupFilesDir, "health_pending.tmp")
        tmp.writeText((JSONObject.wrap(result) as JSONObject).toString())
        tmp.renameTo(File(ctx.noBackupFilesDir, "health_pending.json"))
    }

    /** [days] Tage, die [back] Tage vor heute enden (0 = bis jetzt). */
    suspend fun read(ctx: Context, days: Int, back: Int = 0): Map<String, Any?> {
        val app = ctx.applicationContext
        if (HealthConnectClient.getSdkStatus(app) != HealthConnectClient.SDK_AVAILABLE) return mapOf("state" to "nohc")
        val c = HealthConnectClient.getOrCreate(app)
        val perms = c.permissionController.getGrantedPermissions()
        fun may(name: String) = (P + name) in perms
        val zone = ZoneId.systemDefault()
        val offset = back.coerceIn(0, 730).toLong()
        val today = LocalDate.now(zone).minusDays(offset)
        val first = today.minusDays((days.coerceIn(1, 30) - 1).toLong())
        val from = first.atStartOfDay(zone).toInstant()
        val now = if (offset == 0L) Instant.now() else today.plusDays(1).atStartOfDay(zone).toInstant()
        val out = Out(zone)

        // Schritte und Strecke: je App und Tag über die Summenbildung von Health Connect (ohne Doppelzählung).
        if (may("READ_STEPS")) part {
            val apps = all(c, StepsRecord::class, from, now).map { it.metadata.dataOrigin.packageName }.toSet()
            var day = first
            while (!day.isAfter(today)) {
                val start = day.atStartOfDay(zone).toInstant()
                val end = minOf(day.plusDays(1).atStartOfDay(zone).toInstant(), now)
                for (pkg in apps) {
                    val n = c.aggregate(AggregateRequest(setOf(StepsRecord.COUNT_TOTAL), TimeRangeFilter.between(start, end), setOf(DataOrigin(pkg))))[StepsRecord.COUNT_TOTAL]
                    if (n != null && n > 0) out.add(day, "steps", pkg, n)
                }
                day = day.plusDays(1)
            }
        }

        if (may("READ_EXERCISE")) part {
            val sessions = all(c, ExerciseSessionRecord::class, from, now)
            val byDay = sessions.groupBy { out.day(it.startTime) to it.metadata.dataOrigin.packageName }
            for ((key, list) in byDay) {
                val walks = ArrayList<List<Int>>()
                val sport = ArrayList<List<Any>>()
                for (s in list) {
                    var meters = 0
                    if (may("READ_DISTANCE")) part {
                        val d = c.aggregate(
                            AggregateRequest(
                                setOf(DistanceRecord.DISTANCE_TOTAL),
                                TimeRangeFilter.between(s.startTime, s.endTime),
                                setOf(DataOrigin(key.second)),
                            )
                        )[DistanceRecord.DISTANCE_TOTAL]
                        meters = d?.inMeters?.toInt() ?: 0
                    }
                    val start = out.minute(s.startTime)
                    val end = start + Duration.between(s.startTime, s.endTime).toMinutes().toInt()
                    if (s.exerciseType in walkTypes) walks.add(listOf(start, end, meters))
                    sport.add(listOf(start, end, meters, sportNames[s.exerciseType] ?: "Sonstiger Sport"))
                }
                if (walks.isNotEmpty()) out.add(key.first, "walks", key.second, walks.sortedBy { it[0] })
                out.add(key.first, "sport", key.second, sport.sortedBy { it[0] as Int })
            }
        }

        // Schlaf zählt für den Tag, an dem er endet.
        if (may("READ_SLEEP")) part {
            val list = all(c, SleepSessionRecord::class, from.minus(Duration.ofHours(18)), now)
            for ((key, items) in list.groupBy { out.day(it.endTime) to it.metadata.dataOrigin.packageName }) {
                if (key.first.isBefore(first)) continue
                var total = 0L
                var covered = Instant.MIN
                for (s in items.sortedBy { it.startTime }) {
                    val begin = maxOf(s.startTime, covered)
                    if (s.endTime.isAfter(begin)) {
                        total += Duration.between(begin, s.endTime).toMinutes()
                        covered = s.endTime
                    }
                }
                out.add(key.first, "sleep", key.second, total)
                // Phasen in Minuten: tief, REM, leicht; nur wenn das Gerät sie liefert.
                val stages = items.flatMap { it.stages }
                fun minutes(kind: Int) = stages.filter { it.stage == kind }.sumOf { Duration.between(it.startTime, it.endTime).toMinutes() }
                val phases = listOf(minutes(SleepSessionRecord.STAGE_TYPE_DEEP), minutes(SleepSessionRecord.STAGE_TYPE_REM), minutes(SleepSessionRecord.STAGE_TYPE_LIGHT))
                if (phases.sum() > 0) out.add(key.first, "phases", key.second, phases)
            }
        }

        if (may("READ_WEIGHT")) part {
            latest(out, "weight", all(c, WeightRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.weight.inKilograms }
        }
        if (may("READ_BODY_FAT")) part {
            latest(out, "fat", all(c, BodyFatRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.percentage.value }
        }
        if (may("READ_LEAN_BODY_MASS")) part {
            latest(out, "lean", all(c, LeanBodyMassRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.mass.inKilograms }
        }
        if (may("READ_BONE_MASS")) part {
            latest(out, "bone", all(c, BoneMassRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.mass.inKilograms }
        }
        if (may("READ_BODY_WATER_MASS")) part {
            latest(out, "water", all(c, BodyWaterMassRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.mass.inKilograms }
        }
        if (may("READ_BASAL_METABOLIC_RATE")) part {
            latest(out, "bmr", all(c, BasalMetabolicRateRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) {
                it.basalMetabolicRate.inKilocaloriesPerDay
            }
        }
        if (may("READ_BLOOD_PRESSURE")) part {
            latest(out, "bp", all(c, BloodPressureRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) {
                listOf(Math.round(it.systolic.inMillimetersOfMercury).toInt(), Math.round(it.diastolic.inMillimetersOfMercury).toInt())
            }
        }
        if (may("READ_OXYGEN_SATURATION")) part {
            latest(out, "spo2", all(c, OxygenSaturationRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.percentage.value }
        }
        if (may("READ_BODY_TEMPERATURE")) part {
            latest(out, "temp", all(c, BodyTemperatureRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.temperature.inCelsius }
        }
        if (may("READ_RESTING_HEART_RATE")) part {
            latest(out, "rhr", all(c, RestingHeartRateRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.beatsPerMinute }
        }
        if (may("READ_HEART_RATE_VARIABILITY")) part {
            latest(out, "hrv", all(c, HeartRateVariabilityRmssdRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.heartRateVariabilityMillis }
        }
        if (may("READ_VO2_MAX")) part {
            latest(out, "vo2", all(c, Vo2MaxRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.vo2MillilitersPerMinuteKilogram }
        }
        if (may("READ_RESPIRATORY_RATE")) part {
            latest(out, "resp", all(c, RespiratoryRateRecord::class, from, now), { it.time }, { it.metadata.dataOrigin.packageName }) { it.rate }
        }
        if (may("READ_HEART_RATE")) part {
            val recs = all(c, HeartRateRecord::class, maxOf(from, today.minusDays(6).atStartOfDay(zone).toInstant()), now)
            for ((key, items) in recs.groupBy { out.day(it.startTime) to it.metadata.dataOrigin.packageName }) {
                val bpm = items.flatMap { r -> r.samples.map { it.beatsPerMinute } }
                if (bpm.isNotEmpty()) out.add(key.first, "pulse", key.second, Math.round(bpm.average()).toInt())
            }
        }

        // Puls im Schlaf: Mittel während des längsten Schlafs je Tag, als Ersatz für einen fehlenden Ruhepuls.
        if (may("READ_HEART_RATE") && may("READ_SLEEP")) part {
            val nights = all(c, SleepSessionRecord::class, from.minus(Duration.ofHours(18)), now)
                .filter { !out.day(it.endTime).isBefore(first) && Duration.between(it.startTime, it.endTime).toMinutes() >= 180 }
                .groupBy { out.day(it.endTime) }
                .mapValues { (_, list) -> list.maxBy { Duration.between(it.startTime, it.endTime) } }
            for ((day, night) in nights) {
                val recs = all(c, HeartRateRecord::class, night.startTime, night.endTime)
                for ((pkg, items) in recs.groupBy { it.metadata.dataOrigin.packageName }) {
                    val bpm = items.flatMap { r -> r.samples.filter { it.time >= night.startTime && it.time <= night.endTime }.map { it.beatsPerMinute } }
                    if (bpm.size >= 10) out.add(day, "npulse", pkg, Math.round(bpm.average()).toInt())
                }
            }
        }

        val labels = out.rows.map { it["a"] as String }.toSet().associateWith { pkg ->
            try {
                val pm = app.packageManager
                pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
            } catch (_: Throwable) {
                pkg
            }
        }
        val missing = (extraPermissions + (P + "READ_STEPS")).count { it !in perms }
        return mapOf("state" to "ok", "rows" to out.rows, "labels" to labels, "missing" to missing)
    }
}
