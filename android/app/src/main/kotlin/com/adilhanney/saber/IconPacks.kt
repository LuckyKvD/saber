package com.adilhanney.saber

import android.content.Context
import android.content.Intent
import android.content.res.Resources
import android.graphics.drawable.Drawable
import org.xmlpull.v1.XmlPullParser

/** Liest installierte Symbolpakete (appfilter.xml nach dem verbreiteten ADW/Nova-Muster). */
class IconPacks(private val context: Context) {
    private class Pack(val updated: Long, val res: Resources, val names: Map<String, String>)

    private var loaded: Pair<String, Pack>? = null

    fun installed(): List<Map<String, String>> {
        val pm = context.packageManager
        val out = LinkedHashMap<String, String>()
        for (action in listOf("org.adw.launcher.THEMES", "com.gau.go.launcherex.theme", "com.novalauncher.THEME")) {
            for (info in pm.queryIntentActivities(Intent(action), 0)) {
                val app = info.activityInfo.applicationInfo
                out[app.packageName] = pm.getApplicationLabel(app).toString()
            }
        }
        return out.entries.sortedBy { it.value.lowercase() }.map { mapOf("package" to it.key, "label" to it.value) }
    }

    fun updated(pack: String): Long =
        try { context.packageManager.getPackageInfo(pack, 0).lastUpdateTime } catch (_: Throwable) { 0L }

    fun icon(pack: String, pkg: String, cls: String): Drawable? {
        return try {
            val p = load(pack) ?: return null
            // Erst die genaue Startaktivität, sonst irgendein Eintrag derselben App.
            val name = p.names["$pkg/$cls"] ?: p.names["$pkg/"] ?: return null
            var id = p.res.getIdentifier(name, "drawable", pack)
            if (id == 0) id = p.res.getIdentifier(name, "mipmap", pack)
            if (id == 0) null else p.res.getDrawable(id, null)
        } catch (_: Throwable) {
            null
        }
    }

    @Synchronized
    private fun load(pack: String): Pack? {
        val stamp = updated(pack)
        loaded?.let { if (it.first == pack && it.second.updated == stamp) return it.second }
        val res = context.packageManager.getResourcesForApplication(pack)
        val names = HashMap<String, String>()
        val xml = res.getIdentifier("appfilter", "xml", pack)
        if (xml != 0) {
            val parser = res.getXml(xml)
            try { read(parser, names) } finally { parser.close() }
        } else {
            res.assets.open("appfilter.xml").use { stream ->
                val parser = android.util.Xml.newPullParser()
                parser.setInput(stream, null)
                read(parser, names)
            }
        }
        val result = Pack(stamp, res, names)
        loaded = pack to result
        return result
    }

    private fun read(parser: XmlPullParser, out: HashMap<String, String>) {
        var event = parser.eventType
        while (event != XmlPullParser.END_DOCUMENT) {
            if (event == XmlPullParser.START_TAG && parser.name == "item") {
                // component="ComponentInfo{paket/klasse}"
                val component = parser.getAttributeValue(null, "component") ?: ""
                val drawable = parser.getAttributeValue(null, "drawable") ?: ""
                val inner = component.substringAfter('{', "").substringBefore('}')
                val pkg = inner.substringBefore('/', "")
                var cls = inner.substringAfter('/', "")
                if (pkg.isNotEmpty() && cls.isNotEmpty() && drawable.isNotEmpty()) {
                    if (cls.startsWith(".")) cls = pkg + cls
                    out.putIfAbsent("$pkg/$cls", drawable)
                    out.putIfAbsent("$pkg/", drawable)
                }
            }
            event = parser.next()
        }
    }
}
