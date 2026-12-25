package com.adilhanney.saber

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.Gravity
import android.view.SurfaceView
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Das Videofenster über anderen Apps. Eigene Aufgabe, getrennt von Feder: So bleibt Feder
 * (auch als Startbildschirm) in voller Größe, während nur dieses Fenster klein ist.
 */
class VideoWindowActivity : Activity() {
    companion object {
        /** Kanal zurück zu Feder; wird beim Anmelden gesetzt. */
        var channel: MethodChannel? = null
        private var current = WeakReference<VideoWindowActivity>(null)

        fun stop() {
            current.get()?.let {
                it.reported = true
                it.finishAndRemoveTask()
            }
        }
    }

    private var player: ExoPlayer? = null
    private lateinit var surface: SurfaceView
    private var aspect = Rational(16, 9)
    private var wasSmall = false
    private var reported = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        current = WeakReference(this)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        surface = SurfaceView(this)
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        root.addView(surface, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT, Gravity.CENTER))
        setContentView(root)
        if (!play(intent)) {
            finishAndRemoveTask()
            return
        }
        shrink()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        reported = false
        play(intent)
        shrink()
    }

    private fun play(i: Intent): Boolean {
        val uri = i.getStringExtra("uri") ?: return false
        player?.release()
        val w = i.getIntExtra("w", 16).coerceAtLeast(1)
        val h = i.getIntExtra("h", 9).coerceAtLeast(1)
        aspect = ratio(w, h)
        val http = DefaultHttpDataSource.Factory().setAllowCrossProtocolRedirects(true)
        val p = ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(this, http)))
            .build()
        p.setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
        p.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) {
                    report(expand = false, ended = true)
                    finishAndRemoveTask()
                }
            }
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.height > 0 && size.width > 0) {
                    aspect = ratio(size.width, size.height)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try { setPictureInPictureParams(params()) } catch (_: Throwable) {}
                    }
                }
            }
        })
        p.setVideoSurfaceView(surface)
        p.setMediaItem(MediaItem.fromUri(Uri.parse(uri)), i.getLongExtra("startMs", 0L))
        p.setPlaybackSpeed(i.getFloatExtra("speed", 1f))
        p.playWhenReady = true
        p.prepare()
        player = p
        return true
    }

    // Android erlaubt nur Seitenverhältnisse zwischen 1:2,39 und 2,39:1.
    private fun ratio(w: Int, h: Int): Rational {
        val r = w.toDouble() / h.toDouble()
        return if (r > 2.39) Rational(239, 100) else if (r < 1.0 / 2.39) Rational(100, 239) else Rational(w, h)
    }

    private fun params(): PictureInPictureParams = PictureInPictureParams.Builder().setAspectRatio(aspect).build()

    private fun shrink() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        surface.post {
            try { enterPictureInPictureMode(params()) } catch (_: Throwable) {}
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        if (isInPictureInPictureMode) {
            wasSmall = true
        } else if (wasSmall) {
            wasSmall = false
            // Großziehen führt zurück zu Feder; beim Schließen (X) ist die Seite schon gestoppt.
            surface.postDelayed({
                if (!isFinishing && !reported && hasWindowFocus()) {
                    report(expand = true, ended = false)
                    startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    finishAndRemoveTask()
                }
            }, 500)
        }
    }

    private fun report(expand: Boolean, ended: Boolean) {
        if (reported) return
        reported = true
        val p = player
        channel?.invokeMethod("window-closed", mapOf("ms" to (p?.currentPosition ?: 0L), "expand" to expand, "ended" to ended))
    }

    override fun onStop() {
        super.onStop()
        // Bildschirm aus: nur anhalten, das Fenster bleibt.
        if (!(getSystemService(POWER_SERVICE) as android.os.PowerManager).isInteractive) {
            player?.pause()
            return
        }
        // Fenster weggewischt oder geschlossen.
        if (!isChangingConfigurations) {
            report(expand = false, ended = false)
            player?.release()
            player = null
            finishAndRemoveTask()
        }
    }

    override fun onDestroy() {
        player?.release()
        player = null
        if (current.get() === this) current.clear()
        super.onDestroy()
    }
}
