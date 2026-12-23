package com.adilhanney.saber

import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Color
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.ImageView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
                        result.success(bytes != null && show(bytes))
                    }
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

    private fun show(bytes: ByteArray): Boolean {
        val target = targets().firstOrNull() ?: return false
        var p = presentation
        if (p == null || p.display.displayId != target.displayId || !p.isShowing) {
            close()
            p = SlidePresentation(activity, target)
            p.show()
            presentation = p
        }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return false
        p.image.setImageBitmap(bitmap)
        return true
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

    private class SlidePresentation(context: Context, display: Display) :
        Presentation(context, display, android.R.style.Theme_Black_NoTitleBar_Fullscreen) {
        val image = ImageView(getContext()).apply {
            setBackgroundColor(Color.BLACK)
            scaleType = ImageView.ScaleType.FIT_CENTER
        }

        override fun onCreate(savedInstanceState: Bundle?) {
            super.onCreate(savedInstanceState)
            window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            setContentView(
                image,
                ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT),
            )
        }
    }
}
