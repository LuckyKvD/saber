package com.adilhanney.saber

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.provider.DocumentsContract
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/** Ein Auftrag: eine Datei aus dem Netz in einen Unterordner der Feder-Bibliothek schreiben. */
class MediaSaveJob(
    val id: String,
    val title: String,
    val url: String,
    val tree: String,
    val sub: String,
    val name: String,
    @Volatile var mobile: Boolean,
    @Volatile var roaming: Boolean,
    @Volatile var doc: String?,
) {
    @Volatile var state = "waiting" // waiting, running, paused, done, error, cancelled
    @Volatile var done = 0L
    @Volatile var total = -1L
    @Volatile var message = ""
    @Volatile var cancel = false
    @Volatile var lastEnd = -1L

    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id, "state" to state, "done" to done, "total" to total, "message" to message, "doc" to doc,
    )
}

/** Hintergrunddienst mit Benachrichtigung: lädt nacheinander, setzt nach Abbruch fort und hält sich an die Netz-Einstellungen. */
class MediaSaveService : Service() {
    companion object {
        val jobs = ConcurrentHashMap<String, MediaSaveJob>()
        const val CHANNEL = "feder_media_save"
        const val NOTE_ID = 4711
        const val ACTION_CANCEL = "de.luckykvd.feder.MEDIA_SAVE_CANCEL"

        fun begin(ctx: Context, j: MediaSaveJob) {
            jobs[j.id] = j
            val i = Intent(ctx, MediaSaveService::class.java)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }
    }

    private val pool = Executors.newSingleThreadExecutor()
    private val queued = HashSet<String>()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startFg(notification("Medien speichern", "Bereite vor …", 0, -1))
        if (intent?.action == ACTION_CANCEL) {
            jobs[intent.getStringExtra("id")]?.cancel = true
        }
        for (j in jobs.values.toList()) {
            if (j.state == "waiting" && queued.add(j.id)) pool.execute { run(j) }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        pool.shutdownNow()
        super.onDestroy()
    }

    private fun startFg(n: Notification) {
        if (Build.VERSION.SDK_INT >= 29) startForeground(NOTE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(NOTE_ID, n)
    }

    private fun notification(title: String, text: String, done: Int, max: Int, id: String? = null): Notification {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Medien speichern", NotificationManager.IMPORTANCE_LOW))
        }
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        b.setSmallIcon(android.R.drawable.stat_sys_download).setContentTitle(title).setContentText(text).setOngoing(true).setOnlyAlertOnce(true)
        if (max > 0) b.setProgress(max, done, false) else b.setProgress(0, 0, true)
        if (id != null) {
            val ci = Intent(this, MediaSaveService::class.java).setAction(ACTION_CANCEL).putExtra("id", id)
            val pi = PendingIntent.getService(this, id.hashCode(), ci, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            b.addAction(Notification.Action.Builder(0, "Abbrechen", pi).build())
        }
        return b.build()
    }

    private fun show(j: MediaSaveJob) {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val pct = if (j.total > 0) (j.done * 100 / j.total).toInt() else 0
        val text = when (j.state) {
            "paused" -> "Wartet auf erlaubtes Netz" + (if (j.total > 0) " ($pct %)" else "")
            else -> if (j.total > 0) "$pct %" else "Läuft"
        }
        nm.notify(NOTE_ID, notification(j.title, text, pct, if (j.total > 0) 100 else -1, j.id))
    }

    private fun networkOk(j: MediaSaveJob): Boolean {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val net = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(net) ?: return false
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) return false
        val local = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        if (!local && caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) {
            if (!j.mobile) return false
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING) && !j.roaming) return false
        }
        return true
    }

    private fun run(j: MediaSaveJob) {
        var fails = 0
        try {
            val tree = Uri.parse(j.tree)
            if (j.doc == null) j.doc = createDoc(tree, j)
            val doc = Uri.parse(j.doc)
            while (true) {
                if (j.cancel) {
                    try { DocumentsContract.deleteDocument(contentResolver, doc) } catch (_: Throwable) {}
                    j.state = "cancelled"
                    return
                }
                if (!networkOk(j)) {
                    j.state = "paused"; show(j)
                    Thread.sleep(6000)
                    continue
                }
                try {
                    j.state = "running"; show(j)
                    transfer(j, doc)
                    j.state = "done"
                    return
                } catch (e: IOException) {
                    fails++
                    j.message = e.message ?: "Netzfehler"
                    if (fails > 30) throw e
                    j.state = "paused"; show(j)
                    Thread.sleep(6000)
                }
            }
        } catch (e: InterruptedException) {
            j.state = "paused"
        } catch (e: Throwable) {
            j.state = "error"
            j.message = e.message ?: e.toString()
        } finally {
            queued.remove(j.id)
            if (jobs.values.none { it.state == "waiting" || it.state == "running" || it.state == "paused" }) {
                val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                stopForeground(STOP_FOREGROUND_REMOVE)
                nm.cancel(NOTE_ID)
                stopSelf()
            }
        }
    }

    private fun docSize(doc: Uri): Long {
        contentResolver.query(doc, arrayOf(DocumentsContract.Document.COLUMN_SIZE), null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0)) return it.getLong(0)
        }
        return 0
    }

    private fun transfer(j: MediaSaveJob, doc: Uri) {
        var have = docSize(doc)
        val c = URL(j.url).openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 20000
            c.readTimeout = 30000
            c.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124 Mobile Safari/537.36")
            if (have > 0) c.setRequestProperty("Range", "bytes=$have-")
            val code = c.responseCode
            val append: Boolean
            when {
                code == 206 -> { append = true; j.total = have + c.contentLengthLong }
                code == 416 && have > 0 -> { j.done = have; j.total = have; return } // schon komplett
                code in 200..299 -> { append = false; have = 0; j.total = c.contentLengthLong }
                else -> throw IllegalStateException("Server antwortet mit $code")
            }
            j.done = have
            val startAt = have
            val out = contentResolver.openOutputStream(doc, if (append) "wa" else "wt") ?: throw IllegalStateException("Datei nicht schreibbar")
            out.use { o ->
                c.inputStream.use { inp ->
                    val buf = ByteArray(64 * 1024)
                    var lastShow = 0L
                    while (true) {
                        if (j.cancel) return
                        val n = inp.read(buf)
                        if (n < 0) break
                        o.write(buf, 0, n)
                        j.done += n
                        val now = System.currentTimeMillis()
                        if (now - lastShow > 1000) {
                            lastShow = now
                            if (!networkOk(j)) throw IOException("Netz nicht erlaubt")
                            show(j)
                        }
                    }
                    o.flush()
                }
            }
            if (j.total > 0 && j.done < j.total) {
                // Ende des Datenstroms ohne neue Bytes beim Fortsetzen: Der Server hat nichts mehr, die Datei ist fertig.
                if (j.done > 0 && (j.done == startAt || j.done == j.lastEnd)) {
                    j.total = j.done
                    return
                }
                j.lastEnd = j.done
                throw IOException("Übertragung unvollständig")
            }
        } finally {
            c.disconnect()
        }
    }

    private fun createDoc(tree: Uri, j: MediaSaveJob): String {
        val r = contentResolver
        var parentId = DocumentsContract.getTreeDocumentId(tree)
        var parent = DocumentsContract.buildDocumentUriUsingTree(tree, parentId)
        for (part in j.sub.split('/').filter { it.isNotEmpty() }) {
            var found: String? = null
            r.query(
                DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId),
                arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE),
                null, null, null,
            )?.use { c ->
                while (c.moveToNext()) {
                    if (c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR && c.getString(1) == part) { found = c.getString(0); break }
                }
            }
            if (found == null) {
                val d = DocumentsContract.createDocument(r, parent, DocumentsContract.Document.MIME_TYPE_DIR, part) ?: throw IllegalStateException("Ordner nicht anlegbar")
                found = DocumentsContract.getDocumentId(d)
            }
            parentId = found!!
            parent = DocumentsContract.buildDocumentUriUsingTree(tree, parentId)
        }
        val d = DocumentsContract.createDocument(r, parent, "video/mp4", j.name) ?: throw IllegalStateException("Datei nicht anlegbar")
        return d.toString()
    }
}

/** Kanal zu Dart: start, cancel, status. */
class MediaSaveChannel(private val activity: Activity) {
    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/mediasave").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        val id = call.argument<String>("id")!!
                        val old = MediaSaveService.jobs[id]
                        if (old != null && (old.state == "running" || old.state == "paused" || old.state == "waiting")) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val j = MediaSaveJob(
                            id, call.argument<String>("title") ?: "", call.argument<String>("url")!!, call.argument<String>("tree")!!,
                            call.argument<String>("sub") ?: "", call.argument<String>("name")!!,
                            call.argument<Boolean>("mobile") ?: false, call.argument<Boolean>("roaming") ?: false, call.argument<String>("doc"),
                        )
                        MediaSaveService.begin(activity.applicationContext, j)
                        result.success(null)
                    }
                    "policy" -> {
                        val m = call.argument<Boolean>("mobile") ?: false
                        val r = call.argument<Boolean>("roaming") ?: false
                        for (j in MediaSaveService.jobs.values) { j.mobile = m; j.roaming = r }
                        result.success(null)
                    }
                    "cancel" -> {
                        MediaSaveService.jobs[call.argument<String>("id")]?.cancel = true
                        result.success(null)
                    }
                    "status" -> result.success(MediaSaveService.jobs.values.map { it.toMap() })
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("mediasave", e.toString(), null)
            }
        }
    }
}
