package com.adilhanney.saber

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** Musik von Tiefenlicht: zwei Abspieler im Wechsel mit weicher Überblendung; Stille an den Rändern wird übersprungen. */
class TlMusic {
    private class Voice(val player: MediaPlayer, val path: String)

    private var current: Voice? = null
    private var incoming: Voice? = null
    private var fadeMs = 2500
    private var fadeLength = 0
    private var progress = 0
    private var volume = 0.5f
    private var paused = false

    private val handler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    /** Hörbarer Bereich je Datei (Millisekunden). */
    private val trims = HashMap<String, Pair<Int, Int>>()

    private val tick = object : Runnable {
        override fun run() {
            step()
            handler.postDelayed(this, STEP.toLong())
        }
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/tlmusic").setMethodCallHandler { call, result ->
            try {
                call.argument<Double>("volume")?.let { volume = it.toFloat() }
                call.argument<Int>("fade")?.let { fadeMs = it.coerceIn(0, 5000) }
                when (call.method) {
                    "play" -> play(call.argument<String>("path")!!)
                    "settings" -> if (incoming == null) current?.player?.setVolume(volume, volume)
                    "pause" -> {
                        paused = true
                        current?.player?.pause()
                        incoming?.player?.pause()
                    }
                    "resume" -> {
                        paused = false
                        current?.player?.start()
                        incoming?.player?.start()
                    }
                    "stop" -> stop()
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                result.success(true)
            } catch (e: Exception) {
                stop()
                result.success(false)
            }
        }
    }

    fun stop() {
        handler.removeCallbacks(tick)
        current?.player?.release()
        incoming?.player?.release()
        current = null
        incoming = null
        paused = false
    }

    private fun play(path: String) {
        analyse(path)
        if (incoming?.path == path) return
        // Läuft schon eine Überblendung, gilt ihr Ziel ab jetzt als laufender Titel: nie mehr als zwei.
        incoming?.let {
            current?.player?.release()
            current = it
            incoming = null
        }
        val now = current
        if (now == null) {
            current = open(path)?.also {
                it.player.setVolume(volume, volume)
                it.player.start()
            }
            handler.removeCallbacks(tick)
            handler.post(tick)
        } else if (now.path != path) {
            fadeTo(path)
        }
    }

    private fun open(path: String): Voice? {
        val mp = MediaPlayer()
        return try {
            mp.setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build(),
            )
            mp.setDataSource(path)
            mp.prepare()
            trims[key(path)]?.let { mp.seekTo(it.first) }
            Voice(mp, path)
        } catch (e: Exception) {
            mp.release()
            null
        }
    }

    private fun range(v: Voice): Pair<Int, Int> = trims[key(v.path)] ?: Pair(0, v.player.duration)

    /** Kurze Titel werden höchstens über ein Zehntel ihrer Länge geblendet. */
    private fun fadeFor(v: Voice): Int {
        val (start, end) = range(v)
        val length = end - start
        return if (length < 15000) min(fadeMs, length / 10) else fadeMs
    }

    private fun fadeTo(path: String) {
        val next = open(path) ?: return
        fadeLength = fadeFor(next)
        if (fadeLength <= 0) {
            current?.player?.release()
            current = next
            next.player.setVolume(volume, volume)
        } else {
            incoming = next
            progress = 0
            next.player.setVolume(0f, 0f)
        }
        next.player.start()
        if (paused) next.player.pause()
    }

    private fun step() {
        if (paused) return
        val now = current ?: return
        val next = incoming
        if (next != null) {
            progress += STEP
            val part = (progress.toFloat() / fadeLength).coerceAtMost(1f)
            // Gleichbleibende Gesamtlautstärke: Viertelkreis statt gerader Linie.
            val out = cos(part * Math.PI / 2).toFloat() * volume
            val into = sin(part * Math.PI / 2).toFloat() * volume
            now.player.setVolume(out, out)
            next.player.setVolume(into, into)
            if (part >= 1f) {
                now.player.release()
                current = next
                incoming = null
            }
            return
        }
        // Kurz vor dem Ende beginnt derselbe Titel von vorn und wird hineingeblendet.
        val end = range(now).second
        if (!now.player.isPlaying || now.player.currentPosition >= end - fadeFor(now) - STEP) fadeTo(now.path)
    }

    private fun key(path: String) = "$path:${File(path).length()}"

    /** Sucht im Hintergrund die Stille am Anfang und Ende; die Datei bleibt unverändert. */
    private fun analyse(path: String) {
        val id = key(path)
        if (trims.containsKey(id)) return
        worker.execute {
            val found = audible(path) ?: return@execute
            handler.post { trims[id] = found }
        }
    }

    private fun audible(path: String): Pair<Int, Int>? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return null
            val format = extractor.getTrackFormat(track)
            extractor.selectTrack(track)
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            var first = -1L
            var last = -1L
            var fed = false
            var idle = 0
            while (idle < 200) {
                if (!fed) {
                    val at = codec.dequeueInputBuffer(5000)
                    if (at >= 0) {
                        val size = extractor.readSampleData(codec.getInputBuffer(at)!!, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(at, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            fed = true
                        } else {
                            codec.queueInputBuffer(at, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val out = codec.dequeueOutputBuffer(info, 5000)
                if (out < 0) {
                    idle++
                    continue
                }
                idle = 0
                val pcm = codec.outputFormat.let { if (it.containsKey(MediaFormat.KEY_PCM_ENCODING)) it.getInteger(MediaFormat.KEY_PCM_ENCODING) else AudioFormat.ENCODING_PCM_16BIT }
                // Andere Formate als 16 Bit werden nicht beschnitten.
                if (pcm != AudioFormat.ENCODING_PCM_16BIT) return null
                val samples = codec.getOutputBuffer(out)!!.order(java.nio.ByteOrder.nativeOrder()).asShortBuffer()
                var loud = false
                while (samples.hasRemaining()) {
                    if (abs(samples.get().toInt()) > QUIET) {
                        loud = true
                        break
                    }
                }
                if (loud) {
                    if (first < 0) first = info.presentationTimeUs
                    last = info.presentationTimeUs
                }
                codec.releaseOutputBuffer(out, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
            if (first < 0 || last - first < 1_000_000) return null
            return Pair((first / 1000).toInt(), (last / 1000).toInt() + 50)
        } catch (e: Exception) {
            return null
        } finally {
            try {
                codec?.release()
            } catch (e: Exception) {
            }
            extractor.release()
        }
    }

    private companion object {
        const val STEP = 50
        const val QUIET = 400
    }
}
