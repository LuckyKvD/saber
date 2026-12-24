package com.adilhanney.saber

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import java.io.FileInputStream

/**
 * Feder-Ablage: Dateizugriff im vom Nutzer gewählten Ordner (Storage Access Framework).
 * Die Ablage selbst liegt in einem Unterordner des gewählten Ordners und besteht nur aus
 * verschlüsselten Blobs mit Zufallsnamen. Nichts hier kennt Klartext.
 */
object AblageSaf {
    private const val DIR = DocumentsContract.Document.MIME_TYPE_DIR
    private val COLS = arrayOf(
        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
        DocumentsContract.Document.COLUMN_MIME_TYPE,
        DocumentsContract.Document.COLUMN_SIZE,
        DocumentsContract.Document.COLUMN_LAST_MODIFIED,
    )

    private val dirCache = java.util.concurrent.ConcurrentHashMap<String, String>()

    private class Child(val id: String, val name: String, val mime: String, val size: Long, val modified: Long)

    private fun children(ctx: Context, tree: Uri, parentId: String): List<Child> {
        val out = ArrayList<Child>()
        ctx.contentResolver.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId), COLS, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                out.add(
                    Child(
                        c.getString(0), c.getString(1) ?: "", c.getString(2) ?: "",
                        if (c.isNull(3)) -1L else c.getLong(3), if (c.isNull(4)) -1L else c.getLong(4),
                    )
                )
            }
        }
        return out
    }

    /** Unterordner [sub] (auch verschachtelt, getrennt durch „/“) des gewählten Ordners suchen, sonst (wenn [create]) anlegen. */
    private fun dirId(ctx: Context, tree: Uri, sub: String, create: Boolean): String? {
        // Das Archiv verteilt seine Dateien auf viele Unterordner: deren Kennungen merken.
        val cacheKey = if (sub == "Feder-Archiv" || sub.startsWith("Feder-Archiv/")) "$tree|$sub" else null
        if (cacheKey != null) dirCache[cacheKey]?.let { return it }
        var cur = DocumentsContract.getTreeDocumentId(tree)
        for (part in sub.split("/").filter { it.isNotEmpty() }) {
            val hit = children(ctx, tree, cur).firstOrNull { it.mime == DIR && it.name == part }
            if (hit != null) {
                cur = hit.id
                continue
            }
            if (!create) return null
            val parent = DocumentsContract.buildDocumentUriUsingTree(tree, cur)
            val made = DocumentsContract.createDocument(ctx.contentResolver, parent, DIR, part)
                ?: throw IllegalStateException("Ordner nicht anlegbar")
            cur = DocumentsContract.getDocumentId(made)
        }
        if (cacheKey != null) dirCache[cacheKey] = cur
        return cur
    }

    private fun docUri(tree: Uri, id: String) = DocumentsContract.buildDocumentUriUsingTree(tree, id)

    fun handle(ctx: Context, method: String, uri: Uri, call: MethodCall): Any? = when (method) {
        // Dateien (keine Ordner) im Ablage-Unterordner.
        "ablList" -> {
            val sub = call.argument<String>("sub") ?: ""
            val id = dirId(ctx, uri, sub, true)!!
            children(ctx, uri, id).filter { it.mime != DIR }.map {
                mapOf("name" to it.name, "uri" to docUri(uri, it.id).toString(), "size" to it.size, "modified" to it.modified)
            }
        }
        // Neue Datei mit genau diesem Namen. Gibt es den Namen schon, ist das ein Fehler (nie überschreiben).
        "ablCreate" -> {
            val sub = call.argument<String>("sub") ?: ""
            val name = call.argument<String>("name") ?: throw IllegalArgumentException("name fehlt")
            val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
            val id = dirId(ctx, uri, sub, true)!!
            // Der Speicher des Geräts und die SD-Karte überschreiben nie, sie benennen um (Prüfung unten).
            // Dort würde das Auflisten des ganzen Ordners nur bremsen.
            if (uri.authority != "com.android.externalstorage.documents" && children(ctx, uri, id).any { it.name == name }) {
                throw IllegalStateException("exists:$name")
            }
            val doc = DocumentsContract.createDocument(ctx.contentResolver, docUri(uri, id), "application/octet-stream", name)
                ?: throw IllegalStateException("Datei nicht anlegbar")
            // Manche Anbieter hängen eine Endung an oder benennen um: dann ist der Name nicht der verlangte.
            val got = PdfLab.stat(ctx, doc)
            if (got["name"] != name) {
                try { DocumentsContract.deleteDocument(ctx.contentResolver, doc) } catch (_: Throwable) {}
                throw IllegalStateException("name:${got["name"]}")
            }
            ctx.contentResolver.openOutputStream(doc, "wt")?.use { it.write(bytes); it.flush() }
                ?: throw IllegalStateException("Datei nicht schreibbar")
            PdfLab.stat(ctx, doc)
        }
        "ablAppend" -> {
            val bytes = call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("bytes fehlt")
            ctx.contentResolver.openOutputStream(uri, "wa")?.use { it.write(bytes); it.flush() }
                ?: throw IllegalStateException("Datei nicht schreibbar")
            true
        }
        "ablRead" -> {
            val offset = (call.argument<Number>("offset") ?: 0).toLong()
            val length = (call.argument<Number>("length") ?: throw IllegalArgumentException("length fehlt")).toInt()
            val pfd = ctx.contentResolver.openFileDescriptor(uri, "r") ?: throw IllegalStateException("Datei nicht lesbar")
            pfd.use {
                FileInputStream(it.fileDescriptor).use { fi ->
                    val ch = fi.channel
                    ch.position(offset)
                    val buf = java.nio.ByteBuffer.allocate(length)
                    while (buf.hasRemaining()) {
                        if (ch.read(buf) < 0) break
                    }
                    buf.array().copyOf(buf.position())
                }
            }
        }
        // Datei im Ablage-Unterordner umbenennen (für fertig geladene Dateien: erst „.part“, dann Zielname).
        "ablRename" -> {
            val sub = call.argument<String>("sub") ?: ""
            val from = call.argument<String>("from") ?: throw IllegalArgumentException("from fehlt")
            val to = call.argument<String>("to") ?: throw IllegalArgumentException("to fehlt")
            val id = dirId(ctx, uri, sub, true)!!
            val kids = children(ctx, uri, id)
            if (kids.any { it.name == to }) throw IllegalStateException("exists:$to")
            val src = kids.firstOrNull { it.name == from } ?: throw IllegalStateException("missing:$from")
            val out = DocumentsContract.renameDocument(ctx.contentResolver, docUri(uri, src.id), to)
                ?: throw IllegalStateException("Umbenennen nicht möglich")
            val got = PdfLab.stat(ctx, out)
            if (got["name"] != to) throw IllegalStateException("name:${got["name"]}")
            got
        }
        // Nur Unterordner des Archivs, nie der Archiv-Ordner selbst.
        "ablDeleteDir" -> {
            val sub = call.argument<String>("sub") ?: ""
            if (!Regex("Feder-Archiv/[0-9a-f]{2}").matches(sub)) throw IllegalArgumentException("sub")
            val id = dirId(ctx, uri, sub, false)
            if (id != null) {
                DocumentsContract.deleteDocument(ctx.contentResolver, docUri(uri, id))
                dirCache.remove("$uri|$sub")
            }
            true
        }
        "ablSvcStart" -> {
            AblageSyncService.start(ctx, call.argument<String>("text") ?: "Ablage wird abgeglichen")
            true
        }
        "ablSvcStop" -> {
            AblageSyncService.stop(ctx)
            true
        }
        "ablDelete" -> {
            DocumentsContract.deleteDocument(ctx.contentResolver, uri)
            true
        }
        // Alle Dateien unter einem gewählten Ordner, mit relativem Pfad (für den Import).
        "ablWalk" -> {
            val out = ArrayList<Map<String, Any?>>()
            fun walk(docId: String, rel: String) {
                if (out.size >= 100000) return
                for (k in children(ctx, uri, docId).sortedBy { it.name.lowercase() }) {
                    if (k.mime == DIR) {
                        walk(k.id, if (rel.isEmpty()) k.name else "$rel/${k.name}")
                    } else {
                        out.add(
                            mapOf(
                                "rel" to (if (rel.isEmpty()) k.name else "$rel/${k.name}"),
                                "name" to k.name, "uri" to docUri(uri, k.id).toString(),
                                "size" to k.size, "modified" to k.modified,
                            )
                        )
                    }
                }
            }
            walk(DocumentsContract.getTreeDocumentId(uri), "")
            out
        }
        else -> throw UnsupportedOperationException(method)
    }
}
