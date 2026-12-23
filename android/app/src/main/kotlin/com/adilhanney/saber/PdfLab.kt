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
    fun onPicked(ctx: Context, result: MethodChannel.Result, code: Int, data: Intent?, create: Boolean, tree: Boolean = false) {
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
        if (tree) {
            val id = try { DocumentsContract.getTreeDocumentId(uri) } catch (e: Exception) { "" }
            val name = id.substringAfterLast('/').substringAfterLast(':').ifEmpty { "Bibliothek" }
            result.success(mapOf("uri" to uri.toString(), "name" to name, "id" to id))
            return
        }
        result.success(stat(ctx, uri))
    }

    /** Alle PDFs unterhalb eines gewählten Ordners (rekursiv, mit relativem Pfad). */
    fun listTree(ctx: Context, treeUri: Uri, kind: String = "pdf"): List<Map<String, Any?>> {
        val videoExt = setOf("mp4", "m4v", "mkv", "mov", "avi", "webm", "ts")
        fun wanted(name: String, mime: String): Boolean =
            if (kind == "video") mime.startsWith("video/") || videoExt.contains(name.substringAfterLast('.', "").lowercase())
            else if (kind == "books") mime == "application/pdf" || mime == "application/epub+zip" ||
                name.lowercase().endsWith(".pdf") || name.lowercase().endsWith(".epub")
            else mime == "application/pdf" || name.lowercase().endsWith(".pdf")
        val out = ArrayList<Map<String, Any?>>()
        val rootId = DocumentsContract.getTreeDocumentId(treeUri)
        fun walk(docId: String, rel: String, depth: Int) {
            if (depth > 8) return
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, docId)
            ctx.contentResolver.query(
                children,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                    DocumentsContract.Document.COLUMN_SIZE,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED
                ),
                null, null, null
            )?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getString(0)
                    val name = c.getString(1) ?: continue
                    val mime = c.getString(2) ?: ""
                    if (name.startsWith(".")) continue
                    val path = if (rel.isEmpty()) name else "$rel/$name"
                    if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                        walk(id, path, depth + 1)
                    } else if (wanted(name, mime)) {
                        out.add(
                            mapOf(
                                "rel" to path,
                                "name" to name,
                                "size" to (if (c.isNull(3)) -1L else c.getLong(3)),
                                "modified" to (if (c.isNull(4)) -1L else c.getLong(4)),
                                "uri" to DocumentsContract.buildDocumentUriUsingTree(treeUri, id).toString()
                            )
                        )
                    }
                }
            }
        }
        walk(rootId, "", 0)
        return out
    }

    fun stat(ctx: Context, uri: Uri): Map<String, Any?> {
        var name: String? = null
        var size: Long = -1
        var modified: Long = -1
        var flags = 0
        var gotFlags = false
        try {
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
                    if (!c.isNull(3)) {
                        flags = c.getInt(3)
                        gotFlags = true
                    }
                }
            }
        } catch (e: Exception) {
            // Anbieter ohne Dokument-Spalten (z. B. FileProvider): nur Name und Größe abfragen
            ctx.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null, null, null
            )?.use { c ->
                if (c.moveToFirst()) {
                    name = c.getString(0)
                    if (!c.isNull(1)) size = c.getLong(1)
                }
            }
        }
        if (modified < 0 && uri.scheme == "file") {
            modified = java.io.File(uri.path ?: "").lastModified()
        }
        return mapOf(
            "uri" to uri.toString(),
            "name" to name,
            "size" to size,
            "modified" to modified,
            "canWrite" to (if (gotFlags) (flags and DocumentsContract.Document.FLAG_SUPPORTS_WRITE) != 0 else true),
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
            "list" -> listTree(ctx, uri, call.argument<String>("kind") ?: "pdf")
            // Neue PDF direkt im gewählten Bibliotheksordner anlegen (kein Dialog).
            // Unterordner (relativer Pfad, bis Tiefe 3, höchstens 150) eines gewählten Ordners.
            "listDirs" -> {
                val out = ArrayList<String>()
                fun walk(docId: String, rel: String, depth: Int) {
                    // Große Bibliotheken: alle Serien- und Staffelordner müssen dabei sein.
                    if (depth > 2 || out.size >= 5000) return
                    ctx.contentResolver.query(
                        DocumentsContract.buildChildDocumentsUriUsingTree(uri, docId),
                        arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE),
                        null, null, null
                    )?.use { c ->
                        val kids = ArrayList<Triple<String, String, String>>()
                        while (c.moveToNext()) kids.add(Triple(c.getString(0), c.getString(1), c.getString(2)))
                        for ((id, name, mime) in kids.sortedBy { it.second.lowercase() }) {
                            if (mime != DocumentsContract.Document.MIME_TYPE_DIR) continue
                            val r = if (rel.isEmpty()) name else "$rel/$name"
                            out.add(r)
                            walk(id, r, depth + 1)
                        }
                    }
                }
                walk(DocumentsContract.getTreeDocumentId(uri), "", 0)
                out
            }
            "createIn" -> {
                val bytes = call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("bytes fehlt")
                val name = call.argument<String>("name") ?: throw IllegalArgumentException("name fehlt")
                val sub = call.argument<String>("sub")
                var parent = DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
                var parentId = DocumentsContract.getTreeDocumentId(uri)
                for (part in (sub ?: "").split('/').filter { it.isNotEmpty() }) {
                    // Unterordner suchen, sonst anlegen.
                    var foundId: String? = null
                    ctx.contentResolver.query(
                        DocumentsContract.buildChildDocumentsUriUsingTree(uri, parentId),
                        arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE),
                        null, null, null
                    )?.use { c ->
                        while (c.moveToNext()) {
                            if (c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR && c.getString(1) == part) {
                                foundId = c.getString(0)
                                break
                            }
                        }
                    }
                    if (foundId == null) {
                        val created = DocumentsContract.createDocument(ctx.contentResolver, parent, DocumentsContract.Document.MIME_TYPE_DIR, part)
                            ?: throw IllegalStateException("Ordner nicht anlegbar")
                        foundId = DocumentsContract.getDocumentId(created)
                    }
                    parentId = foundId!!
                    parent = DocumentsContract.buildDocumentUriUsingTree(uri, parentId)
                }
                val doc = DocumentsContract.createDocument(ctx.contentResolver, parent, "application/pdf", name)
                    ?: throw IllegalStateException("Datei nicht anlegbar")
                val out = ctx.contentResolver.openOutputStream(doc, "wt")
                    ?: throw IllegalStateException("Datei nicht schreibbar")
                out.use { it.write(bytes); it.flush() }
                stat(ctx, doc)
            }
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
            // Eine Datei löschen (nur nach geprüfter Kopie in die Ablage). Liefert false, wenn der Ordner das nicht erlaubt.
            "deleteDoc" -> try {
                if (DocumentsContract.isDocumentUri(ctx, uri)) DocumentsContract.deleteDocument(ctx.contentResolver, uri)
                else ctx.contentResolver.delete(uri, null, null) > 0
            } catch (e: Exception) {
                false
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
            else -> if (method.startsWith("abl")) AblageSaf.handle(ctx, method, uri, call) else throw UnsupportedOperationException(method)
        }
    }
}
