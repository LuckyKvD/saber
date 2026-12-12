package com.adilhanney.saber

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import java.io.ByteArrayOutputStream

/**
 * Liest die laufenden Mediensitzungen anderer Apps (Spotify, YouTube Music, Podcasts ...) und sendet
 * Play/Pause/Vor/Zurück. Braucht den Benachrichtigungszugriff von Feder (derselbe wie für die roten Punkte).
 * Gelesen werden nur Titel, Interpret und Cover der gerade laufenden Wiedergabe; nichts wird gespeichert.
 */
class MediaWatcher(private val ctx: Context, private val onChange: () -> Unit) {
    private val handler = Handler(Looper.getMainLooper())
    private val manager: MediaSessionManager = ctx.getSystemService(MediaSessionManager::class.java)
    private val component = ComponentName(ctx, FederNotificationListener::class.java)
    private var controllers: List<MediaController> = emptyList()
    private var started = false

    private val callback = object : MediaController.Callback() {
        override fun onPlaybackStateChanged(state: PlaybackState?) = onChange()
        override fun onMetadataChanged(metadata: MediaMetadata?) = onChange()
        override fun onSessionDestroyed() = refresh()
    }

    private val sessionsListener = MediaSessionManager.OnActiveSessionsChangedListener { list ->
        setControllers(list ?: emptyList())
    }

    /** Ohne Benachrichtigungszugriff wirft Android eine SecurityException: dann später nochmal versuchen. */
    fun ensureStarted() {
        if (started) return
        try {
            manager.addOnActiveSessionsChangedListener(sessionsListener, component, handler)
            started = true
            setControllers(manager.getActiveSessions(component))
        } catch (e: SecurityException) {
            started = false
        }
    }

    fun stop() {
        if (started) {
            try { manager.removeOnActiveSessionsChangedListener(sessionsListener) } catch (_: Throwable) {}
            started = false
        }
        for (c in controllers) try { c.unregisterCallback(callback) } catch (_: Throwable) {}
        controllers = emptyList()
    }

    private fun refresh() {
        try {
            setControllers(manager.getActiveSessions(component))
        } catch (e: SecurityException) {
            setControllers(emptyList())
        }
    }

    private fun setControllers(list: List<MediaController>) {
        for (c in controllers) try { c.unregisterCallback(callback) } catch (_: Throwable) {}
        controllers = list
        for (c in list) c.registerCallback(callback, handler)
        onChange()
    }

    fun snapshot(): List<Map<String, Any?>> = controllers.mapNotNull { c ->
        val m = c.metadata
        val st = c.playbackState?.state
        val title = m?.getString(MediaMetadata.METADATA_KEY_TITLE) ?: m?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
        val playing = st == PlaybackState.STATE_PLAYING || st == PlaybackState.STATE_BUFFERING
        if (title.isNullOrBlank() && !playing) return@mapNotNull null
        val artist = m?.getString(MediaMetadata.METADATA_KEY_ARTIST)
            ?: m?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
            ?: m?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
        mapOf(
            "package" to c.packageName,
            "title" to (title ?: ""),
            "artist" to (artist ?: ""),
            "playing" to playing,
        )
    }

    fun art(pkg: String): ByteArray? {
        val m = controllers.firstOrNull { it.packageName == pkg }?.metadata ?: return null
        val bmp: Bitmap = m.getBitmap(MediaMetadata.METADATA_KEY_ART)
            ?: m.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
            ?: m.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
            ?: return null
        val big = maxOf(bmp.width, bmp.height)
        val scaled = if (big > 256) {
            val f = 256f / big
            Bitmap.createScaledBitmap(bmp, maxOf(1, (bmp.width * f).toInt()), maxOf(1, (bmp.height * f).toInt()), true)
        } else bmp
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 85, out)
        return out.toByteArray()
    }

    fun control(pkg: String, action: String) {
        val t = controllers.firstOrNull { it.packageName == pkg }?.transportControls ?: return
        when (action) {
            "play" -> t.play()
            "pause" -> t.pause()
            "next" -> t.skipToNext()
            "prev" -> t.skipToPrevious()
        }
    }
}
