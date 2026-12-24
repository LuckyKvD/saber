package com.adilhanney.saber

import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.graphics.Color
import android.hardware.display.DisplayManager
import android.media.AudioManager
import android.media.audiofx.LoudnessEnhancer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.Gravity
import android.view.SurfaceView
import android.widget.FrameLayout
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Video allein auf dem zweiten Bildschirm (Smart View, Kabel). Der Player läuft
 * hier in Android, das Gerät ist nur die Fernbedienung.
 */
class BigVideo(private val activity: Activity) {
    private var player: ExoPlayer? = null
    private var screen: VideoScreen? = null
    private var lastPosition = 0L
    private var lastDuration = 0L
    private var error: String? = null
    private var enhancer: LoudnessEnhancer? = null
    private var boost = 800

    private val audio: AudioManager
        get() = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var listening = false

    private val manager: DisplayManager
        get() = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager

    private val listener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {}
        override fun onDisplayRemoved(displayId: Int) {
            if (screen?.display?.displayId == displayId) release()
        }
        override fun onDisplayChanged(displayId: Int) {}
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/bigvideo").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "open" -> {
                        val uri = call.argument<String>("uri")
                        if (uri == null) {
                            result.success(false)
                        } else {
                            result.success(
                                open(
                                    uri,
                                    (call.argument<Number>("startMs") ?: 0).toLong(),
                                    (call.argument<Number>("speed") ?: 1.0).toFloat(),
                                    call.argument<Boolean>("play") ?: true,
                                ),
                            )
                        }
                    }
                    "play" -> { player?.play(); result.success(null) }
                    "pause" -> { player?.pause(); result.success(null) }
                    "seek" -> { player?.seekTo((call.argument<Number>("ms") ?: 0).toLong()); result.success(null) }
                    "speed" -> { player?.setPlaybackSpeed((call.argument<Number>("speed") ?: 1.0).toFloat()); result.success(null) }
                    "boost" -> { boost = (call.argument<Number>("mb") ?: 0).toInt(); applyBoost(); result.success(null) }
                    "volume" -> {
                        val up = (call.argument<Number>("dir") ?: 0).toInt() > 0
                        audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, if (up) AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER, AudioManager.FLAG_SHOW_UI)
                        result.success(null)
                    }
                    "state" -> result.success(state())
                    "close" -> { release(); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("bigvideo", e.javaClass.simpleName, null)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun target(): Display? {
        val own = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity.display?.displayId ?: Display.DEFAULT_DISPLAY
        } else {
            activity.windowManager.defaultDisplay.displayId
        }
        return manager.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).firstOrNull { it.displayId != own }
    }

    private fun open(uri: String, startMs: Long, speed: Float, play: Boolean): Boolean {
        val display = target() ?: return false
        release()
        if (!listening) {
            manager.registerDisplayListener(listener, Handler(Looper.getMainLooper()))
            listening = true
        }
        error = null
        lastPosition = startMs
        lastDuration = 0L
        val http = DefaultHttpDataSource.Factory().setAllowCrossProtocolRedirects(true)
        val p = ExoPlayer.Builder(activity)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(activity, http)))
            .build()
        val view = VideoScreen(activity, display)
        try {
            view.show()
        } catch (e: Exception) {
            p.release()
            return false
        }
        p.setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
        p.addListener(object : Player.Listener {
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.height > 0) view.setAspect(size.width * size.pixelWidthHeightRatio / size.height)
            }
            override fun onPlayerError(e: PlaybackException) {
                error = e.errorCodeName
            }
        })
        // Lautheit anheben: Filme kommen über den zweiten Bildschirm sonst leise an.
        try {
            val session = audio.generateAudioSessionId()
            p.audioSessionId = session
            enhancer = LoudnessEnhancer(session)
            applyBoost()
        } catch (_: Exception) {
            enhancer = null
        }
        p.setVideoSurfaceView(view.surface)
        p.setMediaItem(MediaItem.fromUri(Uri.parse(uri)), startMs)
        p.setPlaybackSpeed(speed)
        p.playWhenReady = play
        p.prepare()
        player = p
        screen = view
        return true
    }

    private fun applyBoost() {
        try {
            enhancer?.setTargetGain(boost)
            enhancer?.enabled = boost > 0
        } catch (_: Exception) {
        }
    }

    private fun state(): Map<String, Any?> {
        val p = player
        if (p != null) {
            lastPosition = p.currentPosition
            if (p.duration != C.TIME_UNSET) lastDuration = p.duration
        }
        return mapOf(
            "connected" to (p != null),
            "position" to lastPosition,
            "duration" to lastDuration,
            "playing" to (p != null && p.playWhenReady && p.playbackState != Player.STATE_ENDED),
            "ready" to (p != null && p.playbackState != Player.STATE_IDLE),
            "ended" to (p?.playbackState == Player.STATE_ENDED),
            "error" to error,
        )
    }

    private fun release() {
        player?.let {
            lastPosition = it.currentPosition
            it.release()
        }
        player = null
        try {
            enhancer?.release()
        } catch (_: Exception) {
        }
        enhancer = null
        try {
            screen?.dismiss()
        } catch (_: Exception) {
        }
        screen = null
    }

    fun dispose() {
        release()
        if (listening) manager.unregisterDisplayListener(listener)
        listening = false
    }

    /** Schwarzer Schirm, das Bild mittig im richtigen Seitenverhältnis. */
    private class VideoScreen(context: Context, display: Display) :
        Presentation(context, display, android.R.style.Theme_Black_NoTitleBar_Fullscreen) {
        val surface = SurfaceView(getContext())
        private val root = FrameLayout(getContext()).apply { setBackgroundColor(Color.BLACK) }
        private var aspect = 16f / 9f

        init {
            root.addView(surface, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT, Gravity.CENTER))
            root.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> root.post { fit() } }
        }

        override fun onCreate(savedInstanceState: android.os.Bundle?) {
            super.onCreate(savedInstanceState)
            setContentView(root)
        }

        fun setAspect(value: Float) {
            aspect = value
            fit()
        }

        private fun fit() {
            val w = root.width
            val h = root.height
            if (w <= 0 || h <= 0 || aspect <= 0) return
            var width = w
            var height = (w / aspect).toInt()
            if (height > h) {
                height = h
                width = (h * aspect).toInt()
            }
            val lp = surface.layoutParams as FrameLayout.LayoutParams
            if (lp.width != width || lp.height != height) {
                lp.width = width
                lp.height = height
                surface.layoutParams = lp
            }
        }
    }
}
