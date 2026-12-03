package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Feder-Sprachnotizen: Aufnahme (MediaRecorder, AAC in MP4/m4a) und Wiedergabe
 * (MediaPlayer) über Dateipfade im App-Cache. Verschlüsselung, Ablage und Abgleich
 * übernimmt die Dart-Seite.
 */
class VoiceChannel(private val activity: Activity) {
    companion object {
        const val PERMISSION_CODE = 4712
    }

    private var recorder: MediaRecorder? = null
    private var recordStartedAt = 0L
    private var player: MediaPlayer? = null
    private var permResult: MethodChannel.Result? = null

    fun onPermission(granted: Boolean) {
        permResult?.success(granted)
        permResult = null
    }

    private fun hasPermission() =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun releasePlayer() {
        try { player?.stop() } catch (_: Exception) {}
        try { player?.release() } catch (_: Exception) {}
        player = null
    }

    private fun releaseRecorder() {
        try { recorder?.release() } catch (_: Exception) {}
        recorder = null
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/voice")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "permission" -> {
                        if (hasPermission()) {
                            result.success(true)
                        } else if (permResult != null) {
                            result.error("busy", "Anfrage läuft bereits", null)
                        } else {
                            permResult = result
                            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_CODE)
                        }
                    }
                    "start" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("args", "Pfad fehlt", null)
                        } else if (!hasPermission()) {
                            result.error("denied", "Keine Berechtigung für das Mikrofon", null)
                        } else if (recorder != null) {
                            result.error("busy", "Es läuft bereits eine Aufnahme", null)
                        } else {
                            releasePlayer()
                            try {
                                val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(activity) else MediaRecorder()
                                r.setAudioSource(MediaRecorder.AudioSource.MIC)
                                r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                                r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                                r.setAudioChannels(1)
                                r.setAudioSamplingRate(44100)
                                r.setAudioEncodingBitRate(64000)
                                r.setOutputFile(path)
                                r.prepare()
                                r.start()
                                recorder = r
                                recordStartedAt = System.currentTimeMillis()
                                result.success(true)
                            } catch (e: Exception) {
                                releaseRecorder()
                                result.error("failed", e.message, null)
                            }
                        }
                    }
                    "stop" -> {
                        val r = recorder
                        if (r == null) {
                            result.error("idle", "Keine Aufnahme aktiv", null)
                        } else {
                            val ms = System.currentTimeMillis() - recordStartedAt
                            recorder = null
                            try {
                                r.stop()
                                r.release()
                                result.success(ms)
                            } catch (e: Exception) {
                                // Zu kurz: MediaRecorder wirft, die Datei ist unbrauchbar
                                try { r.release() } catch (_: Exception) {}
                                result.error("too_short", e.message, null)
                            }
                        }
                    }
                    "recording" -> result.success(recorder != null)
                    "play" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("args", "Pfad fehlt", null)
                        } else {
                            releasePlayer()
                            try {
                                val p = MediaPlayer()
                                p.setDataSource(path)
                                p.prepare()
                                p.start()
                                player = p
                                result.success(p.duration)
                            } catch (e: Exception) {
                                releasePlayer()
                                result.error("failed", e.message, null)
                            }
                        }
                    }
                    "state" -> {
                        val p = player
                        if (p == null) {
                            result.success(mapOf("playing" to false, "pos" to 0, "dur" to 0))
                        } else {
                            try {
                                result.success(mapOf("playing" to p.isPlaying, "pos" to p.currentPosition, "dur" to p.duration))
                            } catch (e: Exception) {
                                result.success(mapOf("playing" to false, "pos" to 0, "dur" to 0))
                            }
                        }
                    }
                    "pause" -> {
                        try { player?.pause() } catch (_: Exception) {}
                        result.success(null)
                    }
                    "resume" -> {
                        try { player?.start() } catch (_: Exception) {}
                        result.success(null)
                    }
                    "seek" -> {
                        val ms = call.argument<Int>("ms") ?: 0
                        try { player?.seekTo(ms) } catch (_: Exception) {}
                        result.success(null)
                    }
                    "stopPlay" -> {
                        releasePlayer()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
