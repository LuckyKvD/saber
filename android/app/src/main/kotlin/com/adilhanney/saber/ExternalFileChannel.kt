package com.adilhanney.saber

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Feder: Word-, Excel- und OpenDocument-Dateien aus dem Dateimanager (oder einer anderen App) öffnen.
 * Die Adresse der Originaldatei bleibt erhalten, damit Feder Änderungen dorthin zurückschreiben kann.
 * Lesen und Schreiben laufen über den ContentResolver; große Dateien in einem eigenen Thread.
 */
class ExternalFileChannel(private val activity: Activity) {
    private var channel: MethodChannel? = null
    private var pending: Map<String, Any?>? = null

    companion object {
        private val EXT = setOf("docx", "xlsx", "odt", "ods", "pdf", "pptx", "ics", "vcs", "vcf", "pkpass", "pkpasses")
        private val MIMES = setOf(
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "application/vnd.oasis.opendocument.text",
            "application/vnd.oasis.opendocument.spreadsheet",
            "application/pdf",
            "text/calendar", "text/x-vcalendar", "text/vcard", "text/x-vcard",
            "application/vnd.apple.pkpass", "application/vnd.apple.pkpasses",
            "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        )
        private const val MAX_BYTES = 100 * 1024 * 1024
    }

    fun register(engine: FlutterEngine) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/extfile")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> {
                    val p = pending
                    pending = null
                    result.success(p)
                }
                "read" -> {
                    val uri = Uri.parse(call.argument<String>("uri") ?: "")
                    Thread {
                        try {
                            val bytes = activity.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                            activity.runOnUiThread {
                                if (bytes == null || bytes.size > MAX_BYTES) result.error("read", "Datei nicht lesbar oder zu groß", null)
                                else result.success(bytes)
                            }
                        } catch (e: Exception) {
                            activity.runOnUiThread { result.error("read", e.message, null) }
                        }
                    }.start()
                }
                "write" -> {
                    val uri = Uri.parse(call.argument<String>("uri") ?: "")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.success(false)
                    } else {
                        Thread {
                            val ok = try {
                                // "wt": abschneiden und neu schreiben; erst nach vollständigem Schreiben ist die Datei gültig
                                activity.contentResolver.openOutputStream(uri, "wt")?.use {
                                    it.write(bytes)
                                    it.flush()
                                } != null
                            } catch (e: Exception) {
                                false
                            }
                            activity.runOnUiThread { result.success(ok) }
                        }.start()
                    }
                }
                "handOver" -> {
                    try {
                        handOver(call.argument<String>("path")!!, call.argument<String>("mime")!!, call.argument<Boolean>("send") == true)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("handOver", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Immer mit Auswahl; Feder selbst steht nicht in der Liste. */
    private fun handOver(path: String, mime: String, send: Boolean) {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.federprovider", File(path))
        val target = if (send) Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
        else Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
        target.clipData = ClipData.newRawUri("", uri)
        target.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val chooser = Intent.createChooser(target, "Karte öffnen mit")
        chooser.putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(activity.componentName))
        activity.startActivity(chooser)
    }

    private fun displayName(uri: Uri): String {
        try {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val n = c.getString(0)
                    if (!n.isNullOrEmpty()) return n
                }
            }
        } catch (e: Exception) {
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "Datei"
    }

    /**
     * Prüft einen eingehenden Intent. Gibt true zurück, wenn es eine unterstützte Datei war; der Intent wird dann
     * neutralisiert, damit das Teilen-Plugin keine zweite Kopie anlegt.
     */
    fun handle(intent: Intent?): Boolean {
        if (intent == null) return false
        if (intent.action != Intent.ACTION_VIEW && intent.action != Intent.ACTION_EDIT) return false
        val uri = intent.data ?: return false
        val type = intent.type ?: activity.contentResolver.getType(uri) ?: ""
        val name = displayName(uri)
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext !in EXT && type !in MIMES) return false
        val flags = intent.flags
        try {
            activity.contentResolver.takePersistableUriPermission(
                uri,
                flags and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION),
            )
        } catch (e: Exception) {
            // nicht jede Quelle erlaubt dauerhafte Rechte; für diese Sitzung genügt das übergebene Recht
        }
        val canWrite = (flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION) != 0 ||
            activity.checkUriPermission(
                uri,
                android.os.Process.myPid(),
                android.os.Process.myUid(),
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        pending = mapOf("uri" to uri.toString(), "name" to name, "mime" to type, "canWrite" to canWrite)
        // Neutralisieren: Das Teilen-Plugin liest `intent.data` und würde die Datei sonst zusätzlich kopieren.
        intent.data = null
        intent.clipData = null
        intent.action = Intent.ACTION_MAIN
        // Dart holen lassen (beim Kaltstart ist Dart noch nicht bereit und fragt von selbst nach).
        channel?.invokeMethod("opened", null)
        return true
    }
}
