package com.adilhanney.saber

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Path
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.ViewGroup
import android.view.WindowManager
import android.view.animation.AccelerateInterpolator
import android.view.animation.BounceInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin

/**
 * Zweiter Bildschirm (Smart View, Kabel): Dort erscheint nur das von Dart
 * gelieferte Bild, das Tablet bleibt für die Steuerung frei.
 */
class SecondScreen(private val activity: Activity) {
    private var channel: MethodChannel? = null
    private var presentation: SlidePresentation? = null
    private var listening = false

    private val manager: DisplayManager
        get() = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager

    private val listener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {
            channel?.invokeMethod("changed", null)
        }

        override fun onDisplayRemoved(displayId: Int) {
            if (presentation?.display?.displayId == displayId) close()
            channel?.invokeMethod("changed", null)
        }

        override fun onDisplayChanged(displayId: Int) {}
    }

    fun register(engine: FlutterEngine) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/secondscreen")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "displays" -> {
                        listen()
                        result.success(describe())
                    }
                    "show" -> {
                        val bytes = call.argument<ByteArray>("image")
                        val bitmap = bytes?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
                        result.success(bitmap != null && show(bitmap, call.argument<String>("transition") ?: "", (call.argument<Int>("ms") ?: 0).toLong()))
                    }
                    "showRaw" -> {
                        val bytes = call.argument<ByteArray>("image")
                        val width = call.argument<Int>("width") ?: 0
                        val height = call.argument<Int>("height") ?: 0
                        if (bytes == null || width <= 0 || height <= 0 || bytes.size < width * height * 4) {
                            result.success(false)
                        } else {
                            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(bytes, 0, width * height * 4))
                            result.success(show(bitmap, "", 0L))
                        }
                    }
                    "cast" -> result.success(openCast())
                    "close" -> {
                        close()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("secondscreen", e.javaClass.simpleName + ": " + e.message, null)
            }
        }
    }

    private fun listen() {
        if (listening) return
        manager.registerDisplayListener(listener, Handler(Looper.getMainLooper()))
        listening = true
    }

    @Suppress("DEPRECATION")
    private fun ownDisplayId(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) activity.display?.displayId ?: Display.DEFAULT_DISPLAY
        else activity.windowManager.defaultDisplay.displayId

    /** Bildschirme, auf denen Android eine eigene Darstellung erlaubt (ohne den, auf dem Feder läuft). */
    private fun targets(): List<Display> {
        val own = ownDisplayId()
        return manager.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).filter { it.displayId != own }
    }

    /** Alle Bildschirme samt Eignung, damit man sieht, was Android meldet. */
    @Suppress("DEPRECATION")
    private fun describe(): List<Map<String, Any>> {
        val own = ownDisplayId()
        val usable = targets().map { it.displayId }.toSet()
        return manager.displays.map { d ->
            val size = android.graphics.Point()
            d.getRealSize(size)
            mapOf(
                "name" to (d.name ?: ""),
                "width" to size.x,
                "height" to size.y,
                "own" to (d.displayId == own),
                "usable" to (d.displayId in usable),
            )
        }
    }

    private fun show(bitmap: Bitmap, transition: String, ms: Long): Boolean {
        val target = targets().firstOrNull() ?: return false
        var p = presentation
        if (p == null || p.display.displayId != target.displayId || !p.isShowing) {
            close()
            p = SlidePresentation(activity, target)
            p.show()
            presentation = p
        }
        p.showSlide(bitmap, transition, ms)
        return true
    }

    /** Öffnet die Auswahl des Systems für drahtlose Bildschirme (bei Samsung Smart View). */
    private fun openCast(): Boolean {
        val tries = listOfNotNull(
            Intent(Settings.ACTION_CAST_SETTINGS),
            activity.packageManager.getLaunchIntentForPackage("com.samsung.android.smartmirroring"),
        )
        for (intent in tries) {
            try {
                activity.startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    fun close() {
        try {
            presentation?.dismiss()
        } catch (_: Exception) {
        }
        presentation = null
    }

    fun dispose() {
        close()
        if (listening) manager.unregisterDisplayListener(listener)
        listening = false
    }

    /** Zeigt ein Bild klötzchenweise: [reveal] von 0 (nichts) bis 1 (alles). */
    private class PixelImageView(context: Context) : ImageView(context) {
        var reveal = 1f
            set(value) {
                field = value
                invalidate()
            }

        override fun onDraw(canvas: Canvas) {
            if (reveal >= 1f) {
                super.onDraw(canvas)
                return
            }
            val cell = maxOf(8f, width / 80f)
            val limit = (reveal * 1000).toInt()
            val path = Path()
            var y = 0
            while (y * cell < height) {
                var x = 0
                while (x * cell < width) {
                    if (abs((x * 73856093) xor (y * 19349663)) % 1000 < limit) {
                        path.addRect(x * cell, y * cell, (x + 1) * cell, (y + 1) * cell, Path.Direction.CW)
                    }
                    x++
                }
                y++
            }
            canvas.save()
            canvas.clipPath(path)
            super.onDraw(canvas)
            canvas.restore()
        }
    }

    private class SlidePresentation(context: Context, display: Display) :
        Presentation(context, display, android.R.style.Theme_Black_NoTitleBar_Fullscreen) {
        private val root = FrameLayout(getContext()).apply { setBackgroundColor(Color.BLACK) }
        private var current: ImageView? = null

        /** Legt die neue Folie mit ihrem Übergang über die alte. */
        fun showSlide(bitmap: Bitmap, transition: String, ms: Long) {
            // Eingestellte Dauer, sonst die übliche je Art.
            val DURATION = if (ms > 0) ms else 500L
            val SLOW = if (ms > 0) ms else 650L
            val FALL = if (ms > 0) ms else 900L
            val next = PixelImageView(context).apply {
                if (transition != "pixel") setBackgroundColor(Color.BLACK)
                scaleType = ImageView.ScaleType.FIT_CENTER
                setImageBitmap(bitmap)
            }
            val old = current
            current = next
            // Reste eines noch laufenden Übergangs entfernen.
            for (i in root.childCount - 1 downTo 0) {
                val child = root.getChildAt(i)
                if (child !== old) {
                    child.animate().cancel()
                    root.removeViewAt(i)
                }
            }
            old?.animate()?.cancel()
            old?.translationX = 0f
            old?.alpha = 1f
            old?.clipBounds = null
            old?.translationY = 0f
            old?.rotation = 0f
            old?.rotationY = 0f
            root.scaleX = 1f
            root.scaleY = 1f
            root.addView(next, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            val width = root.width.toFloat()
            if (old == null || transition.isEmpty() || width <= 0) {
                if (old != null) root.removeView(old)
                return
            }
            val done = Runnable { root.removeView(old) }
            val height = root.height.toFloat()
            val distance = 12000 * resources.displayMetrics.density
            when (transition) {
                "pixel" -> {
                    next.reveal = 0f
                    ValueAnimator.ofFloat(0f, 1f).apply {
                        duration = SLOW
                        addUpdateListener { next.reveal = it.animatedValue as Float }
                        addListener(object : AnimatorListenerAdapter() {
                            override fun onAnimationEnd(animation: Animator) {
                                next.reveal = 1f
                                done.run()
                            }
                        })
                        start()
                    }
                }
                "cube" -> {
                    old.cameraDistance = distance
                    next.cameraDistance = distance
                    old.pivotX = width
                    old.pivotY = height / 2
                    next.pivotX = 0f
                    next.pivotY = height / 2
                    next.translationX = width
                    next.rotationY = 90f
                    old.animate().translationX(-width).rotationY(-90f).setDuration(SLOW).start()
                    next.animate().translationX(0f).rotationY(0f).setDuration(SLOW).withEndAction(done).start()
                    // Der Würfel rückt während der Drehung nach hinten.
                    ValueAnimator.ofFloat(0f, 1f).apply {
                        duration = SLOW
                        addUpdateListener {
                            val s = 1f - 0.3f * sin(PI * (it.animatedValue as Float)).toFloat()
                            root.scaleX = s
                            root.scaleY = s
                        }
                        start()
                    }
                }
                "page" -> {
                    old.bringToFront()
                    old.cameraDistance = distance
                    old.pivotX = 0f
                    old.pivotY = height / 2
                    old.animate().rotationY(-90f).setDuration(SLOW).withEndAction(done).start()
                }
                "fallin" -> {
                    next.translationY = -height
                    next.animate().translationY(0f).setInterpolator(BounceInterpolator()).setDuration(FALL).withEndAction(done).start()
                }
                "fallout" -> {
                    old.bringToFront()
                    old.animate().translationY(height * 1.3f).rotation(14f).setInterpolator(AccelerateInterpolator()).setDuration(FALL).withEndAction(done).start()
                }
                "push" -> {
                    next.translationX = width
                    old.animate().translationX(-width).setDuration(DURATION).start()
                    next.animate().translationX(0f).setDuration(DURATION).withEndAction(done).start()
                }
                "wipe" -> {
                    val height = root.height
                    next.clipBounds = Rect(width.toInt(), 0, width.toInt(), height)
                    ValueAnimator.ofFloat(1f, 0f).apply {
                        duration = DURATION
                        addUpdateListener {
                            next.clipBounds = Rect((width * it.animatedValue as Float).toInt(), 0, width.toInt(), height)
                        }
                        addListener(object : AnimatorListenerAdapter() {
                            override fun onAnimationEnd(animation: Animator) {
                                next.clipBounds = null
                                done.run()
                            }
                        })
                        start()
                    }
                }
                else -> {
                    next.alpha = 0f
                    next.animate().alpha(1f).setDuration(DURATION).withEndAction(done).start()
                }
            }
        }

        override fun onCreate(savedInstanceState: Bundle?) {
            super.onCreate(savedInstanceState)
            window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            setContentView(
                root,
                ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT),
            )
        }
    }
}
