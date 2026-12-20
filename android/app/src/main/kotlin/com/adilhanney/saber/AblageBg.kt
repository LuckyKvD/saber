package com.adilhanney.saber

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Zugang der Ablage zum Ordner auch für die Hintergrundläufe von WorkManager (eigener Flutter-Motor ohne
 * die Kanäle der Hauptaktivität). Wird vom Plugin `feder_net` bei jedem Motor angehängt (per Reflexion,
 * weil das Plugin die App nicht kennt). Nur Ablage-Methoden, nur mit dem App-Kontext.
 */
object AblageBg {
    @JvmStatic
    fun attach(messenger: BinaryMessenger, ctx: Context) {
        val app = ctx.applicationContext
        val main = Handler(Looper.getMainLooper())
        MethodChannel(messenger, "de.luckykvd.feder/ablagebg").setMethodCallHandler { call, result ->
            if (!call.method.startsWith("abl")) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            Thread {
                try {
                    val uri = Uri.parse(call.argument<String>("uri") ?: "")
                    val out = AblageSaf.handle(app, call.method, uri, call)
                    main.post { result.success(out) }
                } catch (t: Throwable) {
                    main.post { result.error("ablage_" + call.method, t.toString(), null) }
                }
            }.start()
        }
    }
}
