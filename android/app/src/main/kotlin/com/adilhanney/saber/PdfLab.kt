package com.adilhanney.saber

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.FileOutputStream
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Feder PDF-Labor (Phase 0): nur Testwerkzeug. Liest und schreibt PDFs per
 * Storage Access Framework (keine MANAGE_EXTERNAL_STORAGE-Berechtigung).
 */
object PdfLab {
    fun onPicked(ctx: Context, result: MethodChannel.Result, code: Int, data: Intent?, create: Boolean) {
        val uri = data?.data
        if (code != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            ctx.contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
        } catch (e: Exception) {
            // Nicht jeder Anbieter erlaubt dauerhaften Zugriff; Lesen/Schreiben geht oft trotzdem.
        }
        result.success(stat(ctx, uri))
    }

    fun stat(ctx: Context, uri: Uri): Map<String, Any?> {
        var name: String? = null
        var size: Long = -1
        var modified: Long = -1
        var flags = 0
        ctx.contentResolver.query(
            uri,
            arrayOf(
                OpenableColumns.DISPLAY_NAME,
                OpenableColumns.SIZE,
                DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                DocumentsContract.Document.COLUMN_FLAGS
            ),
            null, null, null
        )?.use { c ->
            if (c.moveToFirst()) {
                name = c.getString(0)
                if (!c.isNull(1)) size = c.getLong(1)
                if (!c.isNull(2)) modified = c.getLong(2)
                if (!c.isNull(3)) flags = c.getInt(3)
            }
        }
        return mapOf(
            "uri" to uri.toString(),
            "name" to name,
            "size" to size,
            "modified" to modified,
            "canWrite" to ((flags and DocumentsContract.Document.FLAG_SUPPORTS_WRITE) != 0),
        )
    }

    fun closeFd(fd: Int) {
        ParcelFileDescriptor.adoptFd(fd).close()
    }

    fun handle(ctx: Context, method: String, call: MethodCall): Any? {
        if (method == "closeFd") {
            closeFd((call.argument<Number>("fd") ?: throw IllegalArgumentException("fd fehlt")).toInt())
            return null
        }
        val uri = Uri.parse(call.argument<String>("uri") ?: throw IllegalArgumentException("uri fehlt"))
        return when (method) {
            "stat" -> stat(ctx, uri)
            "read" -> ctx.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                ?: throw IllegalStateException("Datei nicht lesbar")
            "write" -> {
                val bytes = call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("bytes fehlt")
                val mode = call.argument<String>("mode") ?: "wt"
                if (mode != "wt" && mode != "w" && mode != "rwt" && mode != "wa") {
                    throw IllegalArgumentException("Modus nicht erlaubt: $mode")
                }
                val out = ctx.contentResolver.openOutputStream(uri, mode)
                    ?: throw IllegalStateException("Datei nicht schreibbar")
                out.use { it.write(bytes); it.flush() }
                stat(ctx, uri)
            }
            // Dateideskriptor zum synchronen Bereichslesen (pread) aus Dart. Muss mit closeFd freigegeben werden.
            "openFd" -> {
                val pfd = ctx.contentResolver.openFileDescriptor(uri, "r")
                    ?: throw IllegalStateException("Datei nicht lesbar")
                pfd.detachFd()
            }
            // Datei auf [size] Byte kürzen (Rückbau eines misslungenen Anhangs).
            "truncate" -> {
                val size = (call.argument<Number>("size") ?: throw IllegalArgumentException("size fehlt")).toLong()
                val pfd = ctx.contentResolver.openFileDescriptor(uri, "rw")
                    ?: throw IllegalStateException("Datei nicht schreibbar")
                pfd.use { FileOutputStream(it.fileDescriptor).use { fo -> fo.channel.truncate(size) } }
                stat(ctx, uri)
            }
            else -> throw UnsupportedOperationException(method)
        }
    }
}
