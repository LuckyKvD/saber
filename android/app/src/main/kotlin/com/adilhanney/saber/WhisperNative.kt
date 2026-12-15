package com.adilhanney.saber

/** Feder: Anbindung der Offline-Spracherkennung (whisper.cpp). Nur auf arm64-Geräten gebaut. */
object WhisperNative {
    fun interface Progress { fun onProgress(percent: Int) }

    private var loaded: Boolean? = null

    @Synchronized
    fun available(): Boolean {
        loaded?.let { return it }
        loaded = try { System.loadLibrary("feder_whisper"); true } catch (_: Throwable) { false }
        return loaded!!
    }

    @JvmStatic external fun transcribe(model: String, pcm: FloatArray, lang: String, threads: Int, listener: Progress): String?
    @JvmStatic external fun cancel()
}
