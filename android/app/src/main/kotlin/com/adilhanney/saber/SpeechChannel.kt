package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Feder: Sprache in Text umwandeln (Android SpeechRecognizer). Es wird bevorzugt die
 * Erkennung auf dem Gerät genutzt; ob ein Sprachpaket dafür installiert ist, entscheidet Android.
 * Ohne Offline-Paket kann der Systemdienst die Aufnahme zur Erkennung an seinen Anbieter senden.
 * Feder selbst speichert nur den erkannten Text.
 */
class SpeechChannel(private val activity: Activity) {
    private var recognizer: SpeechRecognizer? = null
    private var pending: MethodChannel.Result? = null
    private lateinit var channel: MethodChannel

    private fun hasPermission() =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun finish(text: String?, error: String? = null) {
        val r = pending ?: return
        pending = null
        try { recognizer?.destroy() } catch (_: Exception) {}
        recognizer = null
        if (error != null) r.error("speech", error, null) else r.success(text ?: "")
    }

    private fun errorText(code: Int) = when (code) {
        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Nichts verstanden."
        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Keine Verbindung zum Spracherkennungsdienst."
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Keine Berechtigung für das Mikrofon."
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Die Spracherkennung ist gerade belegt."
        else -> "Spracherkennung fehlgeschlagen (Code $code)."
    }

    // ---------------------------------------------------------------- Transkription einer Aufnahme

    private val main = Handler(Looper.getMainLooper())
    private var tPending: MethodChannel.Result? = null
    private var tRecognizer: SpeechRecognizer? = null
    private var tCancelled = false

    private fun tFinish(text: String?, error: String? = null) {
        val r = tPending ?: return
        tPending = null
        try { tRecognizer?.destroy() } catch (_: Exception) {}
        tRecognizer = null
        if (error != null) r.error("transcribe", error, null) else r.success(text ?: "")
    }

    /** Entschlüsselte Aufnahme (AAC/M4A) in 16-kHz-Mono-PCM (16 Bit) umwandeln. Höchstens [maxSeconds]. */
    private fun decodeToPcm16k(path: String, maxSeconds: Int): ShortArray {
        val ex = MediaExtractor()
        ex.setDataSource(path)
        var track = -1
        for (i in 0 until ex.trackCount) {
            if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) { track = i; break }
        }
        if (track < 0) { ex.release(); throw IllegalStateException("Die Datei enthält keine Tonspur.") }
        ex.selectTrack(track)
        val fmt = ex.getTrackFormat(track)
        val codec = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(fmt, null, null, 0)
        codec.start()
        var rate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var ch = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val limit = maxSeconds * 16000
        val out = ShortArray(limit)
        var n = 0
        var acc = 0.0
        var sum = 0L
        var cnt = 0
        val info = MediaCodec.BufferInfo()
        var inDone = false
        var outDone = false
        try {
            while (!outDone && n < limit) {
                if (!inDone) {
                    val ii = codec.dequeueInputBuffer(10000)
                    if (ii >= 0) {
                        val buf = codec.getInputBuffer(ii)!!
                        val size = ex.readSampleData(buf, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inDone = true
                        } else {
                            codec.queueInputBuffer(ii, 0, size, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val oi = codec.dequeueOutputBuffer(info, 10000)
                if (oi >= 0) {
                    val ob = codec.getOutputBuffer(oi)!!
                    ob.position(info.offset)
                    ob.limit(info.offset + info.size)
                    val sb = ob.order(java.nio.ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                    val frames = sb.remaining() / maxOf(ch, 1)
                    for (f in 0 until frames) {
                        var m = 0
                        for (c in 0 until ch) m += sb.get()
                        sum += m / ch
                        cnt++
                        acc += 16000.0
                        if (acc >= rate) {
                            acc -= rate
                            if (n < limit) out[n++] = (sum / cnt).toShort()
                            sum = 0; cnt = 0
                        }
                    }
                    codec.releaseOutputBuffer(oi, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outDone = true
                } else if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val nf = codec.outputFormat
                    rate = nf.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    ch = nf.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                }
            }
        } finally {
            try { codec.stop() } catch (_: Exception) {}
            codec.release()
            ex.release()
        }
        return out.copyOf(n)
    }

    /** Schnittstellen in ruhigen Stellen, damit Wörter nicht zerschnitten werden (Abschnitte um 30 s). */
    private fun splitChunks(pcm: ShortArray): List<IntRange> {
        val chunks = mutableListOf<IntRange>()
        val rate = 16000
        var start = 0
        while (pcm.size - start > 35 * rate) {
            val from = start + 22 * rate
            val to = start + 32 * rate
            val win = rate / 5
            var best = from
            var bestE = Long.MAX_VALUE
            var p = from
            while (p + win < to) {
                var e = 0L
                for (i in p until p + win step 8) e += Math.abs(pcm[i].toInt())
                if (e < bestE) { bestE = e; best = p + win / 2 }
                p += win / 2
            }
            chunks.add(start until best)
            start = best
        }
        chunks.add(start until pcm.size)
        return chunks
    }

    /** Offline-Abschrift mit Whisper (whisper.cpp): braucht kein Google und keine Netzverbindung. */
    private fun whisper(path: String, model: String, lang: String, result: MethodChannel.Result) {
        if (!WhisperNative.available()) {
            result.error("transcribe", "Die Offline-Erkennung gibt es nur auf 64-Bit-Geräten (arm64).", null)
            return
        }
        if (!java.io.File(model).isFile) { result.error("transcribe", "Das Sprachmodell fehlt. Bitte in den Einstellungen laden.", null); return }
        if (tPending != null) { result.error("busy", "Es läuft bereits ein Abschreiben.", null); return }
        tPending = result
        tCancelled = false
        Thread {
            try {
                val shorts = decodeToPcm16k(path, 20 * 60)
                if (shorts.isEmpty()) { main.post { tFinish("") }; return@Thread }
                val pcm = FloatArray(shorts.size) { shorts[it] / 32768f }
                val text = WhisperNative.transcribe(model, pcm, lang, 4) { pct ->
                    main.post { if (!tCancelled) channel.invokeMethod("tprogress", mapOf("done" to pct, "total" to 100)) }
                }
                main.post {
                    when {
                        tCancelled -> tFinish(null, "Abgebrochen.")
                        text == null -> tFinish(null, "Whisper konnte das Modell nicht laden oder die Aufnahme nicht verarbeiten.")
                        else -> tFinish(text.trim())
                    }
                }
            } catch (e: Throwable) {
                main.post { tFinish(null, "Offline-Abschrift fehlgeschlagen (${e.message ?: e.javaClass.simpleName}).") }
            }
        }.start()
    }

    private fun transcribe(path: String, lang: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33) {
            result.error("transcribe", "Das Abschreiben von Aufnahmen braucht Android 13 oder neuer.", null)
            return
        }
        if (tPending != null) { result.error("busy", "Es läuft bereits ein Abschreiben.", null); return }
        tPending = result
        tCancelled = false
        Thread {
            val pcm: ShortArray
            try {
                pcm = decodeToPcm16k(path, 20 * 60)
            } catch (e: Exception) {
                main.post { tFinish(null, "Die Aufnahme lässt sich nicht lesen (${e.message ?: e.javaClass.simpleName}).") }
                return@Thread
            }
            if (pcm.isEmpty()) { main.post { tFinish("") }; return@Thread }
            val chunks = splitChunks(pcm)
            main.post { runChunk(pcm, chunks, 0, lang, StringBuilder(), onDevice = SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) }
        }.start()
    }

    private fun runChunk(pcm: ShortArray, chunks: List<IntRange>, idx: Int, lang: String, text: StringBuilder, onDevice: Boolean, codes: MutableList<Int> = mutableListOf()) {
        if (tCancelled) { tFinish(null, "Abgebrochen."); return }
        if (idx >= chunks.size) {
            if (text.isNotBlank()) { tFinish(text.toString().trim()); return }
            if (onDevice) { // Dienst auf dem Gerät lieferte nichts: ganzen Lauf mit dem normalen Dienst wiederholen
                runChunk(pcm, chunks, 0, lang, StringBuilder(), false, mutableListOf())
                return
            }
            var peak = 0
            for (v in pcm) peak = maxOf(peak, Math.abs(v.toInt()))
            val svc = try { android.provider.Settings.Secure.getString(activity.contentResolver, "voice_recognition_service") } catch (_: Exception) { null }
            tFinish(null, "Keine Sprache erkannt. Diagnose: Dienst ${svc ?: "unbekannt"}, Fehlercodes ${codes.joinToString(",").ifEmpty { "keine" }}, Lautstärke-Spitze $peak von 32767, ${pcm.size / 16000} s.")
            return
        }
        channel.invokeMethod("tprogress", mapOf("done" to idx, "total" to chunks.size))
        val range = chunks[idx]
        val pipe = try { ParcelFileDescriptor.createPipe() } catch (e: Exception) {
            tFinish(null, "Zwischenspeicher nicht möglich."); return
        }
        val rec = if (onDevice) SpeechRecognizer.createOnDeviceSpeechRecognizer(activity) else SpeechRecognizer.createSpeechRecognizer(activity)
        try { tRecognizer?.destroy() } catch (_: Exception) {}
        tRecognizer = rec
        var delivered = false
        fun next(part: String?) {
            if (delivered) return
            delivered = true
            if (!part.isNullOrBlank()) { if (text.isNotEmpty()) text.append(' '); text.append(part.trim()) }
            try { rec.destroy() } catch (_: Exception) {}
            try { pipe[0].close() } catch (_: Exception) {}
            if (tRecognizer === rec) tRecognizer = null
            runChunk(pcm, chunks, idx + 1, lang, text, onDevice, codes)
        }
        val listener = object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
            override fun onPartialResults(partialResults: Bundle?) {}
            override fun onResults(results: Bundle?) {
                next(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull())
            }
            override fun onError(error: Int) {
                if (delivered) return
                codes.add(error)
                when (error) {
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> next(null) // Stille im Abschnitt
                    else -> if (onDevice) { // Dienst auf dem Gerät geht nicht (z. B. Sprache fehlt): normaler Dienst, von vorn
                        delivered = true
                        try { rec.destroy() } catch (_: Exception) {}
                        try { pipe[0].close() } catch (_: Exception) {}
                        runChunk(pcm, chunks, 0, lang, StringBuilder(), false, mutableListOf())
                    } else tFinish(null, errorText(error) + " (Code $error)")
                }
            }
        }
        rec.setRecognitionListener(listener)
        // Reagiert der Dienst gar nicht, nach 45 s als „nichts erkannt“ werten.
        main.postDelayed({ if (!delivered && !tCancelled) listener.onError(SpeechRecognizer.ERROR_SPEECH_TIMEOUT) }, 45000)
        Thread {
            try {
                ParcelFileDescriptor.AutoCloseOutputStream(pipe[1]).use { o ->
                    val b = java.nio.ByteBuffer.allocate((range.last - range.first + 1) * 2 + 16000 * 2 * 2).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                    for (i in range) b.putShort(pcm[i])
                    // 2 s Stille am Ende, damit das Satzende erkannt wird.
                    for (i in 0 until 32000) b.putShort(0)
                    o.write(b.array(), 0, b.position())
                }
            } catch (_: Exception) {}
        }.start()
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            putExtra("android.speech.extra.ENABLE_FORMATTING", "quality")
            putExtra("android.speech.extra.AUDIO_SOURCE", pipe[0])
            putExtra("android.speech.extra.AUDIO_SOURCE_CHANNEL_COUNT", 1)
            putExtra("android.speech.extra.AUDIO_SOURCE_ENCODING", AudioFormat.ENCODING_PCM_16BIT)
            putExtra("android.speech.extra.AUDIO_SOURCE_SAMPLING_RATE", 16000)
        }
        rec.startListening(intent)
    }

    fun register(engine: FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/speech")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(SpeechRecognizer.isRecognitionAvailable(activity))
                "listen" -> {
                    if (!hasPermission()) {
                        result.error("denied", "Keine Berechtigung für das Mikrofon", null)
                    } else if (pending != null) {
                        result.error("busy", "Es läuft bereits eine Spracherkennung", null)
                    } else if (!SpeechRecognizer.isRecognitionAvailable(activity)) {
                        result.error("unavailable", "Auf diesem Gerät gibt es keine Spracherkennung.", null)
                    } else {
                        val lang = call.argument<String>("lang") ?: "de-DE"
                        pending = result
                        val rec = SpeechRecognizer.createSpeechRecognizer(activity)
                        recognizer = rec
                        rec.setRecognitionListener(object : RecognitionListener {
                            override fun onReadyForSpeech(params: Bundle?) {}
                            override fun onBeginningOfSpeech() {}
                            override fun onRmsChanged(rmsdB: Float) {}
                            override fun onBufferReceived(buffer: ByteArray?) {}
                            override fun onEndOfSpeech() {}
                            override fun onEvent(eventType: Int, params: Bundle?) {}
                            override fun onError(error: Int) = finish(null, errorText(error))
                            override fun onResults(results: Bundle?) {
                                val list = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                                finish(list?.firstOrNull() ?: "")
                            }
                            override fun onPartialResults(partialResults: Bundle?) {
                                val list = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                                val t = list?.firstOrNull()
                                if (t != null) channel.invokeMethod("partial", t)
                            }
                        })
                        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
                            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            // Ab Android 13: Satzzeichen und Großschreibung durch die Erkennung (wo vom Anbieter unterstützt).
                            putExtra("android.speech.extra.ENABLE_FORMATTING", "quality")
                            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500L)
                        }
                        rec.startListening(intent)
                    }
                }
                "transcribe" -> {
                    val path = call.argument<String>("path")
                    if (path == null) result.error("args", "Pfad fehlt", null)
                    else if (!SpeechRecognizer.isRecognitionAvailable(activity)) result.error("unavailable", "Auf diesem Gerät gibt es keine Spracherkennung.", null)
                    else transcribe(path, call.argument<String>("lang") ?: "de-DE", result)
                }
                "duration" -> {
                    val path = call.argument<String>("path")
                    if (path == null) result.success(null)
                    else {
                        val r = android.media.MediaMetadataRetriever()
                        try {
                            r.setDataSource(path)
                            result.success(r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull())
                        } catch (e: Exception) {
                            result.success(null)
                        } finally {
                            try { r.release() } catch (_: Exception) {}
                        }
                    }
                }
                "whisperAvailable" -> result.success(WhisperNative.available())
                "whisper" -> {
                    val path = call.argument<String>("path")
                    val model = call.argument<String>("model")
                    if (path == null || model == null) result.error("args", "Pfad oder Modell fehlt", null)
                    else whisper(path, model, call.argument<String>("lang") ?: "de", result)
                }
                "transcribeCancel" -> {
                    tCancelled = true
                    if (WhisperNative.available()) WhisperNative.cancel()
                    try { tRecognizer?.cancel() } catch (_: Exception) {}
                    tFinish(null, "Abgebrochen.")
                    result.success(null)
                }
                "stop" -> {
                    try { recognizer?.stopListening() } catch (_: Exception) {}
                    result.success(null)
                }
                "cancel" -> {
                    try { recognizer?.cancel() } catch (_: Exception) {}
                    finish(null, "Abgebrochen.")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
