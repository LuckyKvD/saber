package de.luckykvd.feder_net

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Netzauskunft für alle Isolate (auch die Hintergrundläufe von WorkManager):
 * Verbindungsart, „getaktet“ (Hotspot), Roaming und Land des Mobilfunknetzes der Daten-SIM.
 * Braucht keine Standortberechtigung. Ohne Netz oder Dienst bleibt das Land leer.
 */
class FederNetPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "de.luckykvd.feder/netinfo").also { it.setMethodCallHandler(this) }
        // Ablage-Ordnerzugang für Hintergrundläufe: die App hängt ihren Kanal an jeden Motor (Reflexion, das Plugin kennt die App nicht).
        try {
            Class.forName("com.adilhanney.saber.AblageBg")
                .getMethod("attach", io.flutter.plugin.common.BinaryMessenger::class.java, Context::class.java)
                .invoke(null, binding.binaryMessenger, binding.applicationContext)
        } catch (e: Throwable) {
            // ohne App-Klasse (Tests) einfach nicht anhängen
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "info") {
            result.notImplemented()
            return
        }
        val c = context
        if (c == null) {
            result.success(mapOf("type" to "other", "metered" to false, "country" to ""))
            return
        }
        result.success(info(c))
    }

    companion object {
        fun info(c: Context): Map<String, Any> {
            var type = "other"
            var metered = false
            try {
                val cm = c.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                if (caps == null ||
                    !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
                    !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                ) {
                    type = "none"
                } else {
                    metered = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                    type = if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                        "wifi"
                    } else if (caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) {
                        if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)) "cell" else "roaming"
                    } else {
                        "other"
                    }
                }
            } catch (e: Throwable) {
                type = "other"
            }
            return mapOf("type" to type, "metered" to metered, "country" to country(c))
        }

        /** Land (ISO-Kürzel, klein) des Mobilfunknetzes, über das die Daten laufen; leer, wenn unbekannt. */
        private fun country(c: Context): String {
            return try {
                val tm = c.getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
                val subId = SubscriptionManager.getDefaultDataSubscriptionId()
                val t = if (subId != SubscriptionManager.INVALID_SUBSCRIPTION_ID) tm.createForSubscriptionId(subId) else tm
                (t.networkCountryIso ?: "").lowercase()
            } catch (e: Throwable) {
                ""
            }
        }
    }
}
