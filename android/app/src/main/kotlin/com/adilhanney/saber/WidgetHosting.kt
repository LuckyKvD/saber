package com.adilhanney.saber

import android.app.Activity
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetHostView
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.FrameLayout
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Widgets anderer Apps auf dem Feder-Dashboard (AppWidgetHost). Feder liest deren Inhalt nicht aus:
 * die Ansicht gehört der jeweiligen App und wird nur eingebettet (PlatformView "feder/appwidget").
 * Widget-IDs gelten nur auf diesem Gerät.
 */
class WidgetHosting(private val activity: Activity) {
    private val ui = Handler(Looper.getMainLooper())
    private val bg = Executors.newSingleThreadExecutor()
    private val manager: AppWidgetManager = AppWidgetManager.getInstance(activity)
    private val host = AppWidgetHost(activity.applicationContext, HOST_ID)
    private var listening = false
    private var pending: MethodChannel.Result? = null
    private var pendingId = -1

    companion object {
        const val HOST_ID = 4711
        const val REQ_BIND = 7101
        const val REQ_CONFIGURE = 7102
    }

    fun register(engine: FlutterEngine) {
        engine.platformViewsController.registry.registerViewFactory("feder/appwidget", Factory())
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/widgethost").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "list" -> bg.execute {
                        val list = try { providers() } catch (e: Throwable) { emptyList<Map<String, Any?>>() }
                        ui.post { result.success(list) }
                    }
                    "preview" -> {
                        val cn = ComponentName(call.argument<String>("package")!!, call.argument<String>("class")!!)
                        bg.execute {
                            val bytes = try { preview(cn) } catch (e: Throwable) { null }
                            ui.post { result.success(bytes) }
                        }
                    }
                    "bind" -> bind(ComponentName(call.argument<String>("package")!!, call.argument<String>("class")!!), result)
                    "release" -> {
                        try { host.deleteAppWidgetId(call.argument<Int>("id")!!) } catch (_: Throwable) {}
                        result.success(null)
                    }
                    "valid" -> result.success(manager.getAppWidgetInfo(call.argument<Int>("id")!!) != null)
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("widgethost", e.message, null)
            }
        }
        start()
    }

    fun start() {
        if (listening) return
        try { host.startListening(); listening = true } catch (_: Throwable) {}
    }

    fun dispose() {
        if (listening) {
            listening = false
            try { host.stopListening() } catch (_: Throwable) {}
        }
    }

    private fun providers(): List<Map<String, Any?>> {
        val pm = activity.packageManager
        return manager.installedProviders
            .filter { it.provider.packageName != activity.packageName }
            .map {
                val appLabel = try { pm.getApplicationInfo(it.provider.packageName, 0).loadLabel(pm).toString() } catch (_: Throwable) { it.provider.packageName }
                val dm = activity.resources.displayMetrics
                mapOf(
                    "package" to it.provider.packageName,
                    "class" to it.provider.className,
                    "label" to (it.loadLabel(pm) ?: appLabel),
                    "app" to appLabel,
                    "minW" to Math.round(it.minWidth / dm.density),
                    "minH" to Math.round(it.minHeight / dm.density),
                )
            }
            .sortedWith(compareBy({ (it["app"] as String).lowercase() }, { (it["label"] as String).lowercase() }))
    }

    private fun preview(cn: ComponentName): ByteArray? {
        val info = manager.installedProviders.firstOrNull { it.provider == cn } ?: return null
        val d = info.loadPreviewImage(activity, 0) ?: info.loadIcon(activity, 0) ?: return null
        val w = if (d.intrinsicWidth > 0) d.intrinsicWidth else 256
        val h = if (d.intrinsicHeight > 0) d.intrinsicHeight else 256
        val scale = minOf(1f, 400f / maxOf(w, h))
        val bw = maxOf(1, (w * scale).toInt())
        val bh = maxOf(1, (h * scale).toInt())
        val bmp = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, bw, bh)
        d.draw(Canvas(bmp))
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 90, out)
        return out.toByteArray()
    }

    /** Vergibt eine Widget-ID, bindet das Widget (System fragt einmal) und startet ggf. dessen Einrichtung. */
    private fun bind(cn: ComponentName, result: MethodChannel.Result) {
        if (pending != null) { result.error("busy", "Es läuft schon eine Auswahl", null); return }
        val id = host.allocateAppWidgetId()
        if (manager.bindAppWidgetIdIfAllowed(id, cn)) {
            configureOrFinish(id, result)
            return
        }
        pending = result
        pendingId = id
        val i = Intent(AppWidgetManager.ACTION_APPWIDGET_BIND)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_PROVIDER, cn)
        activity.startActivityForResult(i, REQ_BIND)
    }

    private fun configureOrFinish(id: Int, result: MethodChannel.Result) {
        val info = manager.getAppWidgetInfo(id)
        if (info?.configure != null) {
            pending = result
            pendingId = id
            try {
                host.startAppWidgetConfigureActivityForResult(activity, id, 0, REQ_CONFIGURE, null)
                return
            } catch (_: Throwable) {
                pending = null
                // Einrichtung nicht startbar: Widget trotzdem anzeigen.
            }
        }
        result.success(id)
    }

    fun onActivityResult(req: Int, res: Int, @Suppress("UNUSED_PARAMETER") data: Intent?): Boolean {
        if (req != REQ_BIND && req != REQ_CONFIGURE) return false
        val result = pending
        val id = pendingId
        pending = null
        pendingId = -1
        if (result == null) return true
        if (res != Activity.RESULT_OK) {
            try { host.deleteAppWidgetId(id) } catch (_: Throwable) {}
            result.success(null)
            return true
        }
        if (req == REQ_BIND) configureOrFinish(id, result) else result.success(id)
        return true
    }

    private inner class Factory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
            val id = ((args as? Map<*, *>)?.get("id") as? Number)?.toInt() ?: -1
            return HostedWidget(id)
        }
    }

    private inner class HostedWidget(private val id: Int) : PlatformView {
        private val root = FrameLayout(activity)
        private var hostView: AppWidgetHostView? = null

        init {
            val info = manager.getAppWidgetInfo(id)
            if (info != null) {
                val v = host.createView(activity, id, info)
                v.setAppWidget(id, info)
                hostView = v
                root.addView(v, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
                root.addOnLayoutChangeListener { _, l, t, r, b, _, _, _, _ ->
                    val d = activity.resources.displayMetrics.density
                    val w = ((r - l) / d).toInt()
                    val h = ((b - t) / d).toInt()
                    if (w > 0 && h > 0) {
                        try { v.updateAppWidgetSize(null, w, h, w, h) } catch (_: Throwable) {}
                    }
                }
            }
        }

        override fun getView(): View = root

        override fun dispose() {
            root.removeAllViews()
            hostView = null
        }
    }
}
